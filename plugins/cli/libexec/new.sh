#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# dot cli new <name> [--lang bash|go|rust] [--dir <checkout>]
#
# Add a plugin to a dotfiles checkout, ready to run: `dot <name> status`
# answers as soon as this returns. It writes the plugin (manifest, entry and,
# for Go and Rust, the program the entry builds), the schema of its --json
# output and a test, registers the name in schemas/cli/domains.json, and
# regenerates the command table. What it writes passes the CLI contract
# (tools/ci/check-cli-contract.py): tests/unit/dot-cli/test_cli_new.sh holds
# it to that in each language.
set -euo pipefail

USAGE="dot cli new <name> [--lang bash|go|rust] [--dir <checkout>]"
NAME=""
LANG_CHOICE="bash"
ROOT=""
TEMPLATES=""
VERSION=""

# _refuse STATUS MESSAGE: say why nothing was written.
_refuse() {
  printf 'dot: cli new: %s\n' "$2" >&2
  [[ "$1" != 64 ]] || printf 'Usage: %s\n' "$USAGE" >&2
  exit "$1"
}

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --lang | --dir)
        [[ -n "${2:-}" ]] || _refuse 64 "$1 needs a value"
        if [[ "$1" == --lang ]]; then LANG_CHOICE="$2"; else ROOT="$2"; fi
        shift
        ;;
      -h | --help)
        printf 'Usage: %s\n' "$USAGE"
        exit 0
        ;;
      -*) _refuse 64 "unknown option: $1" ;;
      *)
        [[ -z "$NAME" ]] || _refuse 64 "unexpected argument: $1"
        NAME="$1"
        ;;
    esac
    shift
  done
}

# _check_files: no file of a plugin of this name is there yet.
_check_files() {
  local file
  for file in "schemas/cli/$NAME-status.v1.schema.json" "tests/unit/$NAME/test_dot_$NAME.sh"; do
    [[ ! -e "$ROOT/$file" && ! -L "$ROOT/$file" ]] || _refuse 1 "$file is there already; move it away first"
  done
}

# _check: everything that can be refused is refused before the first write.
_check() {
  [[ "$NAME" =~ ^[a-z]{2,8}$ ]] || _refuse 64 "invalid plugin name '$NAME': 2 to 8 lower-case letters (ADR-020 N1)"
  case "$LANG_CHOICE" in
    bash | go | rust) ;;
    *) _refuse 64 "unsupported --lang $LANG_CHOICE: bash, go or rust" ;;
  esac
  [[ -f "$ROOT/schemas/cli/domains.json" && -f "$ROOT/tools/ci/cli_command_table.py" ]] ||
    _refuse 1 "$ROOT is not a dotfiles checkout; name one with --dir"
  python3 -c 'import tomllib' 2>/dev/null || _refuse 1 "needs python3 3.11 or later"
  if [[ -e "$ROOT/plugins/$NAME" ]] || _name_taken; then
    _refuse 1 "'$NAME' is already a dot command"
  fi
  _check_files
}

# _name_taken: a domain, a built-in or an alias of a plugin has the name.
_name_taken() {
  jq -e --arg n "$NAME" '[.domains[].name, .builtins[], .domains[].shortcuts[].name] | index($n)' \
    "$ROOT/schemas/cli/domains.json" >/dev/null ||
    grep -qE "^alias\|$NAME\|" "$ROOT/lib/dot/data/commands.txt"
}

# _render TEMPLATE FILE: write a template of ../templates with the name and
# the version filled in. The test of a compiled plugin says what builds it, or
# the test runner refuses the build.
_render() {
  local builder=""
  case "$LANG_CHOICE" in go) builder=go ;; rust) builder=cargo ;; esac
  mkdir -p "$(dirname "$2")"
  sed -e "s/@NAME@/$NAME/g" -e "s/@VERSION@/$VERSION/g" \
    -e "s/@BUILDER@/$builder/" -e '/^# test-needs: $/d' "$TEMPLATES/$1.tmpl" >"$2"
}

# _write_plugin DIR: the manifest, the entry and, for Go and Rust, the
# program the entry builds.
_write_plugin() {
  _render dot-plugin.toml "$1/dot-plugin.toml"
  _render "$LANG_CHOICE/entry" "$1/dot-$NAME"
  chmod 0755 "$1/dot-$NAME"
  case "$LANG_CHOICE" in
    go)
      _render go/go.mod "$1/go.mod"
      _render go/main.go "$1/main.go"
      ;;
    rust)
      _render rust/Cargo.toml "$1/Cargo.toml"
      _render rust/Cargo.lock "$1/Cargo.lock"
      _render rust/src/main.rs "$1/src/main.rs"
      ;;
  esac
}

# _register: the name joins the family table, one line like the others.
_register() {
  NAME="$NAME" python3 - "$ROOT/schemas/cli/domains.json" <<'PY'
import json, os, pathlib, sys

path, name = pathlib.Path(sys.argv[1]), os.environ["NAME"]
text = path.read_text()
line = (f'{{ "name": "{name}", "group": "platform", "repo": "dot-{name}", '
        f'"summary": "what dot {name} is for", "shortcuts": [] }}')
head, tail = text.split('\n  ],\n  "builtins"')
text = f'{head},\n    {line}\n  ],\n  "builtins"{tail}'
json.loads(text)
path.write_text(text)
PY
}

main() {
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  TEMPLATES="$ROOT/plugins/cli/templates"
  _parse_args "$@"
  _check
  VERSION="$(sed -n 's/^dotfiles_version *= *"\(.*\)"/\1/p' "$ROOT/defaults/.chezmoidata.toml")"
  _write_plugin "$ROOT/plugins/$NAME"
  _render status.schema.json "$ROOT/schemas/cli/$NAME-status.v1.schema.json"
  _render test.sh "$ROOT/tests/unit/$NAME/test_dot_$NAME.sh"
  chmod 0755 "$ROOT/tests/unit/$NAME/test_dot_$NAME.sh"
  _register
  python3 "$ROOT/tools/ci/cli_command_table.py" --root "$ROOT"
  printf 'Created %s (%s). Try: dot %s status\n' "$ROOT/plugins/$NAME" "$LANG_CHOICE" "$NAME"
  printf 'Then set its summary in dot-plugin.toml and schemas/cli/domains.json, and run make generate.\n'
}

# The proofs' tests call the functions above by themselves.
[[ "${BASH_SOURCE[0]}" != "$0" ]] || main "$@"
