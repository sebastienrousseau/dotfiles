#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/check-test-skips.sh fails when a whole test file skipped itself.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
LOG="$(mktemp "${TMPDIR:-/tmp}/test-skips.XXXXXX")"
trap 'rm -f "${LOG:?}"' EXIT

# check LINES: run it on a log of LINES. Sets RC and OUT.
check() {
  RC=0
  printf '%b' "$1" >"$LOG"
  OUT="$(bash "$REPO_ROOT/tools/ci/check-test-skips.sh" "$LOG" 2>&1)" || RC=$?
}

test_start "a_file_that_ran_nothing_fails"
check 'ok\nSKIP: zsh not installed\n\033[33mSKIP: zsh not installed\033[0m\nTotal failed: 0\n'
assert_equals "1" "$RC" "an unknown reason"
assert_contains '2 zsh not installed' "$OUT" "is named, with how often"

test_start "what_is_allowed_passes"
check 'SKIP: nu is not installed\n  - SKIP one_case: fd not installed\nTotal failed: 0\n'
assert_equals "0" "$RC" "an allowed reason, and a single case that says so: $OUT"
check 'Total failed: 0\n'
assert_equals "0" "$RC" "no skip at all"
check 'SKIP: nu is not installed yet\n'
assert_equals "1" "$RC" "only the whole reason is allowed"

test_start "without_a_log_it_does_not_pass"
check ''
assert_equals "2" "$RC" "an empty log"
assert_contains "Usage:" "$OUT" "says what it wants"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
