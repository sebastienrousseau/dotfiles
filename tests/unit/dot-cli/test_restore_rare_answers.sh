#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# dot doctor restore --git when git does not answer: a question about a
# person's files that has no answer must stop it, never count as "none".
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# restore SCRIPT: SCRIPT with the functions of restore.sh.
restore() { with_lib plugins/doctor/libexec/restore.sh "$1"; }

test_start "a_source_without_git_has_no_history_and_no_ref"
restore 'mkdir plain; SOURCE="$HOME/plain"; mkdir -p "$BACKUP_DIR"; list_backups; echo; rc=0; resolve_git_target main || rc=$?; echo "$rc"'
why="$(bash -c 'source "$1"; dot_source_without_git "$2"' _ "$REPO_ROOT/lib/dot/source-tree.sh" "$H/plain")"
assert_equals "0|1" "$RC|$(tail -n 1 <<<"$OUT")" "a restore from it is refused"
assert_equals "2" "$(grep -cF "$why" <<<"$OUT")" "and both the list and the refusal say why"

# ask QUESTION SETUP: the status and the words of QUESTION after SETUP.
ask() { restore 'SOURCE="$HOME" GIT_COMMIT=HEAD; '"$2"'; rc=0; '"$1"' || rc=$?; echo "$rc"'; }

test_start "a_disk_that_git_cannot_ask_about_is_a_failure"
ask any_case 'git() { return 128; }'
assert_equals "0|1" "$RC|$OUT" "it is not taken for one that tells A from a"
ask any_case 'git() { return 1; }'
assert_equals "0|0" "$RC|$OUT" "a setting nobody made is"
ask any_case 'git() { echo true; }'
assert_equals "0|any-case
0" "$RC|$OUT" "and one that says so is not"

test_start "hidden_edits_without_room_for_an_index_are_a_failure"
ask hidden_edits 'git() { echo "h file"; }; mktemp() { return 1; }'
assert_equals "0|1" "$RC|$OUT" "not an empty list"

test_start "one_question_without_an_answer_stops_a_restore"
answers='git() { [[ " $* " != *" $silent "* ]] || return 1; }; hidden_edits() { [[ "$silent" != hidden ]]; }; any_case() { [[ "$silent" != case ]]; }'
for silent in ls-tree --others hidden case; do
  ask in_the_way "silent=$silent; $answers"
  assert_equals "0|1" "$RC|$OUT" "$silent"
done
ask in_the_way "silent=none; $answers"
assert_equals "0|0" "$RC|$OUT" "with every answer nothing is in the way"

print_summary
