#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test_skip counts a test that did not run apart from those that passed, and
# tools/ci/check-test-skips.sh fails when one is missing something unknown.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
LOG="$(mktemp "${TMPDIR:-/tmp}/test-skips.XXXXXX")"
trap 'rm -f "${LOG:?}"' EXIT

ALLOWED_SKIPS="$LOG.tsv"
export ALLOWED_SKIPS
trap 'rm -f "${LOG:?}" "${LOG:?}.tsv"' EXIT
printf '# a comment\nlinux\tnu is not installed\nmacos\tfish is not installed\n' >"$ALLOWED_SKIPS"

# check LINES [SYSTEM]: run it on a log of LINES. Sets RC and OUT.
check() {
  RC=0
  printf '%b' "$1" >"$LOG"
  OUT="$(bash "$REPO_ROOT/tools/ci/check-test-skips.sh" "$LOG" "${2:-linux}" 2>&1)" || RC=$?
}

test_start "a_file_that_ran_nothing_fails"
check 'ok\nSKIP: zsh is not installed [a_test]\n\033[33mSKIP: zsh is not installed\033[0m\nTotal failed: 0\n'
assert_equals "1" "$RC" "an unknown reason"
assert_contains '2 zsh is not installed' "$OUT" "is named, with how often"

test_start "what_is_allowed_passes"
check 'SKIP: nu is not installed\nSKIP: nu is not installed [one.case-2]\nTotal failed: 0\n'
assert_equals "0" "$RC" "an allowed reason, of a file and of one test: $OUT"
assert_contains "2 skipped" "$OUT" "both are counted"
check 'SKIP: nu is not installed\n' macos
assert_equals "1" "$RC" "what Linux may lack, macOS may not"
check 'Total failed: 0\n'
assert_equals "0" "$RC" "no skip at all"
check 'SKIP: nu is not installed yet\n'
assert_equals "1" "$RC" "only the whole reason is allowed"

test_start "without_a_log_it_does_not_pass"
check ''
assert_equals "2" "$RC" "an empty log"
assert_contains "Usage:" "$OUT" "says what it wants"

check 'SKIP: nu is not installed\n' solaris
assert_equals "2" "$RC" "nor for a system it does not know"

test_start "the_shipped_list_has_both_systems"
for system in linux macos; do
  ALLOWED_SKIPS="" check 'SKIP: ssg is not installed\n' "$system"
  assert_equals "0" "$RC" "$system: $OUT"
done

# The counter: a file of one pass and one skip, through the runner itself.
test_start "a_skip_is_not_a_pass"
RUN="$(mktemp -d "${TMPDIR:-/tmp}/skip-run.XXXXXX")"
trap 'rm -rf "${LOG:?}" "${LOG:?}.tsv" "${RUN:?}"' EXIT
cat >"$RUN/test_one.sh" <<SH
source "$REPO_ROOT/tests/framework/assertions.sh"
test_start "runs"
assert_equals 1 1 "one"
test_start "cannot"
test_skip "nu is not installed"
print_summary
SH
OUT="$(bash "$RUN/test_one.sh")"
assert_contains "RESULTS:1:1:0" "$OUT" "neither run, passed nor failed"
assert_contains "Skipped: 1" "$OUT" "but counted"
assert_contains "SKIP: nu is not installed [cannot]" "$OUT" "and named"

print_summary
