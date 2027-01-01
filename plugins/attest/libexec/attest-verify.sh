#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Verify workstation attestation evidence with the WebAssembly verifier.
##
## Runs `lib/wasm-tools` built for `wasm32-wasip1` under `wasmtime` and feeds
## it an evidence record on stdin. The module has no filesystem, no network
## and no environment: it reads the document, applies the policy and writes a
## verdict. Nothing about the verdict depends on the tools installed on the
## machine under review — which is the point, since that machine is the one
## making the claims.
##
## Usage: dot attest --verify [--json|-j] [--max-age SECS] [FILE]
##        dot attest --json | bash plugins/attest/libexec/attest-verify.sh
##
## Exit codes: 0 every check passed, 1 a check failed, 2 the evidence or the
## toolchain was unusable.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
export REPO_ROOT

# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"

CRATE_DIR="$REPO_ROOT/lib/wasm-tools"
WASM_TARGET="wasm32-wasip1"
DEFAULT_MODULE="$CRATE_DIR/target/$WASM_TARGET/release/dot-sys.wasm"

usage() {
  cat <<'USAGE'
Usage: dot attest --verify [--json|-j] [--max-age SECS] [FILE]

Runs the wasm32-wasip1 build of lib/wasm-tools under wasmtime and checks an
evidence record against the workstation policy. Reads FILE, or stdin, or a
fresh `dot attest --json` when given neither.

  --json, -j        emit the machine-readable verdict
  --max-age SECS    freshness window for `generated_at` (`any` to lift it)
  --help, -h        print this text

Exit codes: 0 every check passed, 1 a check failed, 2 unusable input or
toolchain.
USAGE
}

JSON_MODE=0
MAX_AGE=""
EVIDENCE_FILE=""

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json | -j)
        JSON_MODE=1
        shift
        ;;
      --max-age | -a)
        MAX_AGE="${2:-}"
        shift 2
        ;;
      --verify | -V)
        # Accepted so the flag can be forwarded verbatim from `dot attest`.
        shift
        ;;
      --help | -h)
        usage
        exit 0
        ;;
      --)
        shift
        # Operands after `--` are still the evidence FILE, never options.
        [[ $# -gt 0 ]] && EVIDENCE_FILE="$1"
        break
        ;;
      -*)
        echo "attest-verify: unknown option $1" >&2
        exit 2
        ;;
      *)
        EVIDENCE_FILE="$1"
        shift
        ;;
    esac
  done
}

# Collect the evidence before resolving the runtime or module. Explicit input
# errors must be reported as input errors without requiring a working Wasm
# toolchain (or attempting an unnecessary build) first. Sets EVIDENCE.
collect_evidence() {
  if [[ -n "$EVIDENCE_FILE" ]]; then
    if [[ ! -f "$EVIDENCE_FILE" ]]; then
      echo "attest-verify: no such evidence file: $EVIDENCE_FILE" >&2
      exit 2
    fi
    EVIDENCE="$(cat "$EVIDENCE_FILE")"
  elif [[ ! -t 0 ]]; then
    EVIDENCE="$(cat)"
  else
    EVIDENCE="$(bash "$SCRIPT_DIR/workstation-attestation.sh" --json)"
  fi
}

# Resolve the WebAssembly runtime. `wasmtime` is pinned in mise.toml, shipped
# by flake.nix and the Brewfile, and checked by `dot doctor`.
require_runtime() {
  WASMTIME_BIN="${WASMTIME:-wasmtime}"
  command -v "$WASMTIME_BIN" >/dev/null 2>&1 && return 0
  echo "attest-verify: no WebAssembly runtime found (looked for '$WASMTIME_BIN')." >&2
  echo "attest-verify: install it with 'mise install wasmtime' or set WASMTIME." >&2
  exit 2
}

# Resolve the module, building it on demand when a Rust toolchain is present.
require_module() {
  MODULE="${DOT_SYS_WASM:-$DEFAULT_MODULE}"
  [[ ! -f "$MODULE" ]] || return 0
  if [[ -n "${DOT_SYS_WASM:-}" ]]; then
    echo "attest-verify: DOT_SYS_WASM points at a missing file: $MODULE" >&2
    exit 2
  fi
  if ! command -v cargo >/dev/null 2>&1; then
    echo "attest-verify: no verifier at $MODULE and no cargo to build one." >&2
    echo "attest-verify: build it with:" >&2
    echo "  cargo build --release --target $WASM_TARGET --manifest-path lib/wasm-tools/Cargo.toml" >&2
    exit 2
  fi
  echo "attest-verify: building the verifier for $WASM_TARGET ..." >&2
  if ! cargo build --quiet --release --target "$WASM_TARGET" \
    --manifest-path "$CRATE_DIR/Cargo.toml" --bin dot-sys >&2; then
    echo "attest-verify: the verifier could not be built, so nothing was verified." >&2
    echo "attest-verify: it needs Rust and its $WASM_TARGET target:" >&2
    echo "  rustup default stable && rustup target add $WASM_TARGET" >&2
    exit 2
  fi
}

# print_verdict <verdict> <status>
print_verdict() {
  ui_init
  ui_dot_banner "Diagnostics"
  ui_header "Attestation Verification"
  printf '%s\n' "$1"
  if [[ "$2" -eq 0 ]]; then
    ui_ok "Verdict" "every check passed"
  else
    ui_err "Verdict" "see the failed checks above"
  fi
  ui_info "Verifier" "$MODULE (wasm32-wasip1, $("$WASMTIME_BIN" --version | head -n 1))"
}

parse_args "$@"
collect_evidence
require_runtime
require_module

module_args=(verify)
[[ "$JSON_MODE" -eq 1 ]] && module_args+=(--json)
[[ -n "$MAX_AGE" ]] && module_args+=(--max-age "$MAX_AGE")

set +e
verdict="$(printf '%s' "$EVIDENCE" | "$WASMTIME_BIN" run "$MODULE" "${module_args[@]}")"
status=$?
set -e

if [[ "$JSON_MODE" -eq 1 ]]; then
  printf '%s\n' "$verdict"
  exit "$status"
fi

print_verdict "$verdict" "$status"
exit "$status"
