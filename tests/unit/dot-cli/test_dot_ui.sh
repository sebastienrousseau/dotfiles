#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# `dot ui` (plugins/ui/dot-ui): what dot draws with, for other scripts. In a
# pipe it is plain text, and the statuses are what a script branches on.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

# fed TEXT ARGS...: `dot ui ARGS` with TEXT on stdin.
fed() {
  RC=0
  OUT="$(printf '%s' "$1" | env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" NO_COLOR=1 TERM=dumb TMPDIR="$WORK" ${COV_ENV[@]+"${COV_ENV[@]}"} \
    "$BASH" "$REPO_ROOT/bin/dot" ui "${@:2}" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
}

test_start "ui_alone_says_what_there_is"
sandbox_dot ui
assert_equals "0" "$RC" "exits 0"
assert_contains "dot ui select" "$OUT" "with an example"
assert_contains "plain text" "$OUT" "and what draws here"

test_start "a_table_from_tabs"
fed $'Name\tSize\tNote\na\t\tempty size\nlonger\t2' table
assert_equals "0" "$RC" "exits 0"
assert_equals "Name Size Note|a empty size|longer 2" "$(sed 's/  */ /g; s/^ //; s/ $//' <<<"$OUT" | grep -v '─' | paste -sd'|' -)" "titles, rows, and a last line without a newline"
assert_equals "$(grep -b -o 'Note' <<<"$OUT" | cut -d: -f1)" "$(($(sed -n '/empty/p' <<<"$OUT" | grep -b -o 'empty' | cut -d: -f1)))" "an empty cell keeps its place"
fed "" table
assert_equals "0:" "$RC:$OUT" "nothing in, nothing out"

test_start "run_keeps_the_output_of_a_success"
sandbox_dot ui run --label Building sh -c 'echo noise'
assert_equals "0" "$RC" "exits 0"
assert_contains "Building" "$OUT" "the label"
assert_false "[[ '$OUT$ERR' == *noise* ]]" "and no output"

test_start "run_shows_the_output_of_a_failure"
sandbox_dot ui run --label=Building sh -c 'echo reason; exit 3'
assert_equals "3" "$RC" "the command's own status"
assert_contains "reason" "$ERR" "and what it said, on stderr"
sandbox_dot ui run no-such-command
assert_equals "127" "$RC" "also for one that is not there"
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'dot-ui-run.*')" "no temporary file stays"
sandbox_dot ui run --label only
assert_equals "64" "$RC" "a label without a command is a usage error"

test_start "select_without_a_terminal_picks_nothing"
fed $'one\ntwo\n' select --header Which
assert_equals "1:" "$RC:$OUT" "status 1 and no line"

test_start "select_prints_the_pick"
sandbox_stub dot-ui <<'EOF'
echo "$*" >"$WORK/args"
sed -n 2p
EOF
RC=0
OUT="$(printf 'one\ntwo words\n' | env -i WORK="$WORK" HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" TERM=xterm TMPDIR="$WORK" ${COV_ENV[@]+"${COV_ENV[@]}"} \
  "$BASH" "$REPO_ROOT/bin/dot" ui select --header "Which one?" --prompt pick 2>/dev/null)" || RC=$?
assert_equals "0:two words" "$RC:$OUT" "the picked line"
assert_equals "pick --header Which one? --prompt pick" "$(cat "$WORK/args")" "the texts reach the picker"

print_summary
