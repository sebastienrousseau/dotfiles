#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot top becomes the program dot-top on a terminal, when that program has the
# live view, and prints the status card everywhere else.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-top.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1
mkdir -p "$HOME" "$WORK/new" "$WORK/old"

# program FOLDER HELP: a dot-top whose --help says HELP.
program() {
  printf '#!/bin/sh\n[ "$1" = --help ] && { echo "%s"; exit 0; }\necho "LIVE:$#"\n' "$2" >"$1/dot-top"
  chmod +x "${1:?}/dot-top"
}
program "$WORK/new" "Without a command it shows a live view"
program "$WORK/old" "no collectors or TUI are built yet"

on_terminal() { at_terminal "" bash "$REPO_ROOT/plugins/top/dot-top"; }

test_start "dot_top_live_on_a_terminal"
out="$(PATH="$WORK/new:$PATH" on_terminal)"
assert_contains "LIVE:0" "$out" "the program runs, with no words"
assert_not_contains "D O T F I L E S" "$out" "without the card"

test_start "dot_top_card_with_an_older_program"
out="$(PATH="$WORK/old:$PATH" on_terminal)"
assert_contains "D O T F I L E S" "$out" "a dot-top without the live view is not started"

test_start "dot_top_card_without_a_terminal"
out="$(PATH="$WORK/new:$PATH" bash "$REPO_ROOT/plugins/top/dot-top" 2>&1 </dev/null)"
assert_contains "D O T F I L E S" "$out" "a pipe gets the card"

top() { bash "$REPO_ROOT/plugins/top/dot-top" "$@" 2>&1 </dev/null; }

test_start "dot_top_hands_its_commands_on"
printf '#!/bin/sh\n[ "$1" = --help ] && { echo "  report show  x"; exit 0; }\necho "GOT:$*"\nexit 3\n' >"$WORK/new/dot-top"
out="$(PATH="$WORK/new:$PATH" top report show --by model --days 7)"
assert_equals "3|GOT:report show --by model --days 7" "$?|$out" "with every word, and its exit status"
out="$(PATH="$WORK/new:$PATH" top record show)"
assert_equals "1" "$?" "one that this dot-top does not have"
assert_contains "needs the program dot-top" "$out" "says what is needed"
out="$(PATH="$WORK/new:$PATH" top nonsense)"
assert_equals "127" "$?" "a word that is no command"

print_summary
