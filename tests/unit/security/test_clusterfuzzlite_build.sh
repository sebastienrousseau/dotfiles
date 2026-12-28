#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# test-needs: go
# Behavioural test for .clusterfuzzlite/build.sh: with a stub go and a stub
# compile_native_go_fuzzer, every Fuzz* function under fuzz/ is built once,
# under a binary name derived from its own, and the seed corpora are copied.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BUILD="$REPO_ROOT/.clusterfuzzlite/build.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cfl-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
CORPUS="$WORK/src/dotfiles/fuzz/demo_seed_corpus"
mkdir -p "$STUBS" "$WORK/out" "$CORPUS"
: >"$CORPUS/one"

printf '#!/bin/sh\necho "go $*" >>"%s/log"\n' "$WORK" >"$STUBS/go"
cat >"$STUBS/compile_native_go_fuzzer" <<STUB
#!/bin/sh
echo "\$*" >>"$WORK/log"
[ "\$2" != "\${FAIL_ON:-}" ]
STUB
chmod +x "${STUBS:?}"/*

run_build() {
  : >"$WORK/log"
  env PATH="$STUBS:$PATH" SRC="$WORK/src" OUT="$WORK/out" FAIL_ON="${1:-}" \
    bash "$BUILD" </dev/null >/dev/null 2>&1
}

# squash <name>: lower case without underscores, so FuzzUIPickArgs and
# fuzz_ui_pick_args compare equal.
squash() { tr -d '_' <<<"$1" | tr '[:upper:]' '[:lower:]'; }

test_start "cfl_builds_every_harness"
run_build
assert_equals 0 "$?" "the build succeeds"
built="$(awk '/^github/ { print $2 }' "$WORK/log" | sort)"
assert_equals "$(sed -n '/^### Ports/,/^### In-module/s/^| `\(Fuzz[A-Za-z0-9_]*\)` |.*/\1/p' "$REPO_ROOT/docs/security/FUZZING.md" | sort)" "$built" \
  "each one of the documented inventory, once"
if command -v go >/dev/null 2>&1; then
  assert_equals "$(cd "$REPO_ROOT/fuzz" && GOROOT="" GOTOOLCHAIN=local GOFLAGS=-mod=readonly GOPROXY=off go test -list '^Fuzz' . 2>&1 | sed '/^ok/d' | sort)" "$built" \
    "and every one Go finds in the package"
fi

test_start "cfl_shim_first_then_named_binaries"
assert_contains "go get github.com/AdamKorcz/go-118-fuzz-build/testing@" "$(head -n 1 "$WORK/log")" \
  "the testing shim is added before the first build"
assert_contains "github.com/sebastienrousseau/dotfiles/fuzz FuzzInitURLResolver fuzz_init_url_resolver" \
  "$(cat "$WORK/log")" "package, function and binary name are passed in order"
wrong=""
while read -r pkg func binary; do
  [[ "$pkg" == github* ]] || continue
  [[ "$(squash "$binary")" == "$(squash "$func")" ]] || wrong="$wrong $func=$binary"
done <"$WORK/log"
assert_empty "$wrong" "each binary is named after its function"

test_start "cfl_seed_corpora_copied"
assert_file_exists "$WORK/out/demo_seed_corpus/one" "seed corpora land in OUT"

test_start "cfl_failed_harness_stops_the_build"
run_build FuzzSecretKey
assert_equals 1 "$?" "a harness that does not build fails the script"
assert_contains "FuzzSecretKey" "$(tail -n 1 "$WORK/log")" "nothing is built after it"

print_summary
