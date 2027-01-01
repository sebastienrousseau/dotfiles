#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# dot cli new (P2.2): in a copy of the checkout, the plugin it makes in each
# language is one `dot` runs at once, its own test passes, and it keeps the
# CLI contract. What it refuses, it refuses before it writes anything.
# test-needs: go cargo
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cli-new.XXXXXX")"
trap 'chmod -R u+w "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
TREE="$WORK/tree"
# Go and Cargo keep their real homes: the plugin needs no module or crate.
GOPATH="$(go env GOPATH 2>/dev/null)" && export GOPATH
export CARGO_HOME="${CARGO_HOME:-$HOME/.cargo}" RUSTUP_HOME="${RUSTUP_HOME:-$HOME/.rustup}"
export HOME="$WORK/home" XDG_CACHE_HOME="$WORK/home/.cache" XDG_CONFIG_HOME="$WORK/home/.config"
export XDG_DATA_HOME="$WORK/home/.local/share" XDG_STATE_HOME="$WORK/home/.local/state" NO_COLOR=1
mkdir -p "$HOME" "$TREE"
(cd "$REPO_ROOT" && tar -cf - bin lib plugins schemas defaults/.chezmoidata.toml tools/ci tests/framework) |
  tar -xf - -C "$TREE"

# A coverage run counts lines by their path under COV_ROOT, so this makes those
# of the copy count for the originals.
[[ -z "${COV_ROOT:-}" ]] || export COV_ROOT="$TREE"

# new ARGS...: dot cli new in the copy; sets RC and OUT.
new() {
  RC=0
  OUT="$(bash "$TREE/bin/dot" cli new "$@" 2>&1)" || RC=$?
}

# state: the files of the copy and what the registry holds.
state() { (cd "$TREE" && find . -type f | LC_ALL=C sort && cksum schemas/cli/domains.json lib/dot/data/commands.txt); }

# refused STATUS WORDS ARGS...: new ARGS exits STATUS, says WORDS, writes nothing.
refused() {
  local status="$1" words="$2" before
  shift 2
  before="$(state)"
  new "$@"
  assert_equals "$status" "$RC" "dot cli new $*: exit $status"
  assert_contains "$words" "$OUT" "and says why"
  assert_equals "$before" "$(state)" "and writes nothing"
}

test_start "new_refuses_before_it_writes"
refused 64 "invalid plugin name ''"
refused 64 "invalid plugin name 'Bad_Name'" Bad_Name
refused 64 "2 to 8 lower-case letters" toolongname
refused 64 "unsupported --lang ruby" greet --lang ruby
refused 64 "'--lang' needs a value" greet --lang
refused 64 "unknown option '--bogus' for 'dot cli new'" greet --bogus
refused 64 "unexpected argument: again" greet again
refused 1 "'theme' is already a dot command" theme
refused 1 "'help' is already a dot command" help
refused 1 "'sync' is already a dot command" sync
refused 1 "is not a dotfiles checkout" greet --dir "$WORK/home"

test_start "new_shows_its_usage_only_for_a_wrong_command_line"
new Bad_Name
assert_contains "Usage: dot cli new <name>" "$OUT" "for a name that cannot be one"
new theme
assert_not_contains "Usage:" "$OUT" "not for one that is taken"

test_start "new_needs_the_whole_checkout"
mkdir -p "$WORK/half/schemas/cli"
cp "$TREE/schemas/cli/domains.json" "$WORK/half/schemas/cli/"
refused 1 "is not a dotfiles checkout" greet --dir "$WORK/half"

# made NAME LANG: the plugin runs, its test passes.
made() {
  new "$1" --lang "$2"
  assert_equals "0" "$RC" "makes a $2 plugin: $OUT"
  assert_contains "ready" "$(bash "$TREE/bin/dot" "$1" status 2>&1)" "dot $1 status runs it"
  assert_contains "ready" "$(bash "$TREE/bin/dot" "$1" 2>&1)" "and so does dot $1 alone"
  RC=0
  OUT="$(bash "$TREE/tests/unit/$1/test_dot_$1.sh" 2>&1)" || RC=$?
  assert_equals "0" "$RC" "the test it comes with passes: $(grep -A2 '✗' <<<"$OUT")"
  assert_contains ":4:0" "$(grep '^RESULTS:' <<<"$OUT")" "all four checks of it"
  assert_equals "${BUILDER:-}" "$(sed -n 's/^# test-needs: //p' "$TREE/tests/unit/$1/test_dot_$1.sh")" "and tells the test runner what it builds with"
  assert_contains "dot $1 status" "$(bash "$TREE/bin/dot" help "$1" 2>&1)" "dot help lists it"
}

test_start "new_makes_a_bash_plugin"
made greet bash
refused 1 "'greet' is already a dot command" greet

test_start "new_makes_a_go_plugin"
if command -v go >/dev/null && go version >/dev/null 2>&1; then
  BUILDER=go made gopher go
  printf '\nfunc init() { println("rebuilt") }\n' >>"$TREE/plugins/gopher/main.go"
  assert_contains "rebuilt" "$(bash "$TREE/bin/dot" gopher status 2>&1)" "a change to its source is built"
else
  test_skip "go is not installed"
fi

test_start "new_makes_a_rust_plugin"
if command -v cargo >/dev/null && cargo --version >/dev/null 2>&1; then
  BUILDER=cargo made crab rust
  assert_equals "" "$(cd "$TREE/plugins/crab" && find . -name target)" "and builds outside the checkout"
else
  test_skip "cargo is not installed"
fi

test_start "new_without_the_compiler"
new needy --lang go
RC=0
OUT="$(PATH="$(for t in bash env dirname find mkdir; do dirname "$(command -v "$t")"; done | sort -u | grep -v mise | tr '\n' ':')" \
  bash -c 'command() { [[ "$2" != go ]] && builtin command "$@"; }; export -f command; exec "$0" status' \
  "$TREE/plugins/needy/dot-needy" 2>&1)" || RC=$?
assert_equals "1:dot needy: needs go to build it" "$RC:$OUT" "the entry says what it needs"

test_start "new_keeps_the_cli_contract"
if python3 -c 'import jsonschema' 2>/dev/null; then
  assert_equals "CLI contract: pass" "$(python3 "$TREE/tools/ci/check-cli-contract.py" --root "$TREE" 2>&1)" \
    "every plugin made here passes"
else
  test_skip "jsonschema is not installed"
fi
assert_equals "" "$(cd "$TREE" && python3 tools/ci/cli_command_table.py --check 2>&1)" "the command table is up to date"
assert_equals "" "$(cd "$TREE" && python3 tools/ci/check-plugin-imports.py 2>&1 | grep -i fail)" "and it loads only the SDK"

print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
