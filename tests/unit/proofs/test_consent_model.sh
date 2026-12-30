#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Consent.lean says when a command that asked may go on. Here
# the real ui_confirm is asked at a real pseudo-terminal, or without one, and
# answered as each row says. Then every command that asks is looked at: none
# may read an answer by itself.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/terminal.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-consent.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="${WORK:?}/home" NO_COLOR=1 TERM=xterm
mkdir -p "${HOME:?}" "${WORK:?}/stubs"
# Like gum: the question on stderr, the answer as the status.
printf '#!/bin/sh\nshift; echo "$@" >&2\nexit "$GUM_STATUS"\n' >"${WORK:?}/stubs/gum"
chmod +x "${WORK:?}/stubs/gum"
PATH="${WORK:?}/stubs:$PATH"

test_start "the_question_is_answered_as_in_the_model"
python3 "$REPO_ROOT/tests/framework/consent_rows.py" "${BASH:-bash}" "$REPO_ROOT/lib/dot/ui.sh" \
  "$PROOF_VECTORS/consent.tsv" >"${WORK:?}/rows"
proof_differences consent "${WORK:?}/rows"

test_start "the_time_limit_is_no_answer"
for question in y n; do
  rc=0
  DOTFILES_ACCESSIBILITY=1 at_terminal "" "${BASH:-bash}" -c 'source "$1/lib/dot/ui.sh"; ui_confirm "Go on?" "$2" 0 0 1' \
    _ "$REPO_ROOT" "$question" >/dev/null || rc=$?
  assert_equals "2" "$rc" "a question whose Enter is $question is not answered by waiting"
done

test_start "no_answer_is_said_and_fails"
said() (
  source "$REPO_ROOT/lib/dot/ui.sh"
  rc=0
  ui_not_agreed "$1" --yes 2>&1 || rc=$?
  echo "=$rc"
)
assert_contains "nothing was changed" "$(said 1)" "a no is confirmed"
assert_contains "=0" "$(said 1)" "and is no failure"
assert_contains "add --yes" "$(said 2)" "without an answer the option is named"
assert_contains "=1" "$(said 2)" "and it is a failure"
assert_equals "=0" "$(said 3)" "a preview has nothing to say"

# own_questions: the shipped shell files that read a yes or no themselves.
own_questions() {
  (cd "$REPO_ROOT" && git ls-files -co --exclude-standard bin lib plugins scripts | xargs grep -nE 'gum confirm|\[(y/N|Y/n)\]' 2>/dev/null) |
    grep -vE '^lib/dot/ui-ask\.sh:|^scripts/ops/release\.sh:|\.(md|1\.in|txt|json|toml):|^[^:]*:[0-9]+: *#'
}
test_start "every_command_asks_through_the_one_question"
assert_equals "" "$(own_questions)" "no command has a prompt of its own (release.sh is for maintainers)"

print_summary
