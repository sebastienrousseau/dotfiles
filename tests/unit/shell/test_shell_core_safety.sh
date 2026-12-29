#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The safety layer at a terminal: `>` does not overwrite, a pipe fails with its
# first command, and strict mode asks for a YES. Without a terminal:
# tests/unit/functions/test_confirm_destructive_behavior.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

LAYER="$REPO_ROOT/defaults/dot_config/shell/05-core-safety.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-safety.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT

test_start "a_redirection_does_not_overwrite_a_file"
echo old >"$WORK/file"
run() { env -i "${TRACE_ENV[@]}" HOME="$WORK" PATH=/usr/bin:/bin "$BASH" -c '. "$1"; '"$1" _ "$LAYER" 2>/dev/null; }
run 'echo new >"$HOME/file"'
assert_equals "old" "$(cat "$WORK/file")" "with >"
run 'echo new >|"$HOME/file"'
assert_equals "new" "$(cat "$WORK/file")" "unless it is meant, with >|"

test_start "a_pipe_fails_with_any_of_its_commands"
assert_equals "3" "$(run '(exit 3) | cat; echo $?')" "not only with the last"

# asked ANSWER: what strict mode does when ANSWER is typed at a terminal.
asked() {
  rm -f "${WORK:?}/.dotfiles_destruction.log"
  OUT="$(python3 -I "$REPO_ROOT/tests/framework/pty_run.py" --after "Type YES" --send "$1\\r" -- \
    env -i "${TRACE_ENV[@]}" HOME="$WORK" USER=tester PATH=/usr/bin:/bin DOTFILES_ALIAS_STRICT_MODE=1 \
    "$BASH" -c '. "$1"; dot_confirm_destructive "wipe it" && echo went on' _ "$LAYER")"
  LOG="$(cat "$WORK/.dotfiles_destruction.log" 2>/dev/null)"
}
test_start "strict_mode_goes_on_only_after_a_YES"
asked YES
assert_contains "About to run: wipe it" "$OUT" "it says what is about to run"
assert_contains "went on" "$OUT" "and goes on"
assert_contains $'user=tester' "$LOG" "who"
assert_contains $'action=wipe it\tmode=confirmed' "$LOG" "and what are on record"
for answer in yes no ""; do
  asked "$answer"
  assert_not_contains "went on" "$OUT" "'$answer' is no YES"
  assert_equals "" "$LOG" "and nothing is recorded"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
