#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Scaffold a new `dot` plugin under <dir>/plugins/<name>/ (P2.2 / WP-P2T).
# Usage: new.sh <name> [--lang bash|go|rust] [--dir <repo_root>]
set -euo pipefail

usage() {
  printf 'Usage: %s <name> [--lang bash|go|rust] [--dir <root>]\n' "$(basename "$0")"
}

NAME=""
LANG_CHOICE="bash"
OUT_ROOT="."

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --lang)
        LANG_CHOICE="${2:-}"
        shift 2
        ;;
      --dir)
        OUT_ROOT="${2:-}"
        shift 2
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      -*)
        printf 'dot: cli new: unknown option: %s\n' "$1" >&2
        exit 64
        ;;
      *)
        if [[ -z "$NAME" ]]; then
          NAME="$1"
        else
          printf 'dot: cli new: unexpected argument: %s\n' "$1" >&2
          exit 64
        fi
        shift
        ;;
    esac
  done
}

_write_manifest_and_entry() {
  local pdir="$1"
  mkdir -p "$pdir"
  cat >"$pdir/dot-plugin.toml" <<EOF
domain = "${NAME}"
version = "0.1.0"
summary = "Plugin for dot ${NAME}"

[[commands]]
name = "status"
summary = "Show ${NAME} status"
EOF
  # REUSE-IgnoreStart
  cat >"$pdir/dot-${NAME}" <<EOF
#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail
printf 'dot %s: ok\n' "${NAME}"
EOF
  # REUSE-IgnoreEnd
  chmod 0755 "$pdir/dot-${NAME}"
}

_write_lang_scaffold() {
  local pdir="$1"
  case "$LANG_CHOICE" in
    bash)
      mkdir -p "$pdir/libexec"
      # REUSE-IgnoreStart
      cat >"$pdir/libexec/${NAME}.sh" <<EOF
#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail
printf '%s status: ok\n' "${NAME}"
EOF
      # REUSE-IgnoreEnd
      chmod 0755 "$pdir/libexec/${NAME}.sh"
      ;;
    go)
      printf 'module github.com/sebastienrousseau/dot-%s\n\ngo 1.26\n' "$NAME" >"$pdir/go.mod"
      printf 'package main\n\nimport "fmt"\n\nfunc main() { fmt.Println("dot %s: ok") }\n' "$NAME" >"$pdir/main.go"
      ;;
    rust)
      mkdir -p "$pdir/src"
      printf '[package]\nname = "dot-%s"\nversion = "0.1.0"\nedition = "2024"\nlicense = "Apache-2.0 OR MIT"\n' "$NAME" >"$pdir/Cargo.toml"
      printf 'fn main() { println!("dot %s: ok"); }\n' "$NAME" >"$pdir/src/main.rs"
      ;;
    *)
      printf 'dot: cli new: unsupported --lang %s (use bash, go, or rust)\n' "$LANG_CHOICE" >&2
      exit 64
      ;;
  esac
}

main() {
  _parse_args "$@"
  if [[ -z "$NAME" || ! "$NAME" =~ ^[a-z][a-z0-9-]*$ ]]; then
    printf 'dot: cli new: invalid plugin name %q (must match ^[a-z][a-z0-9-]*$)\n' "$NAME" >&2
    exit 64
  fi
  local pdir="$OUT_ROOT/plugins/$NAME"
  if [[ -e "$pdir" ]]; then
    printf 'dot cli new: plugin already exists: %s\n' "$pdir" >&2
    exit 1
  fi
  _write_manifest_and_entry "$pdir"
  _write_lang_scaffold "$pdir"
  printf 'created %s (%s)\n' "$pdir" "$LANG_CHOICE"
}

main "$@"
