#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# tools/ci/check-hollow-tests.py fails for a test that passes whatever the
# code does, and for no other: each case is one test file in a tree of its own.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/hollow.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/tests/unit" "$WORK/tests/framework" "$WORK/tests/unit/fixtures"
CASE="$WORK/tests/unit/test_case.sh"

# lint ARGS...: its exit status and output, in GOT.
lint() {
  local out rc=0
  out="$(cd "$WORK" && python3 "$REPO_ROOT/tools/ci/check-hollow-tests.py" "$@" 2>&1)" || rc=$?
  GOT="$rc $out"
}
RUN='bash "$SCRIPT" --help >/dev/null || true; print_summary'

test_start "hollow_tests_fail"
while IFS= read -r assertion; do
  printf '%s\n%s\n' "$RUN" "$assertion" >"$CASE"
  lint
  assert_equals "1 tests/unit/test_case.sh: asserts only that files exist or that true is true
hollow tests: 1 of 1 checked" "$(head -n 2 <<<"$GOT")" "$assertion"
done <<'ASSERTIONS'
assert_file_exists "$SCRIPT" "the script exists"
assert_dir_exists "$WORK"
  if [[ -f x ]]; then assert_file_exists x; fi
assert_true "true" "completed"
assert_true true
assert_true "[[ -f '$SCRIPT' ]]" "exists"
assert_false "false" "completed"
assert_equals "skip" "skip" "not here"
assert_file_exists x && assert_true "true"
ASSERTIONS
printf '%s\nassert_true \\\n  "true"\n# if it ran: TESTS_PASSED++, else assert_equals 0 "$rc"\n' "$RUN" >"$CASE"
lint
assert_equals "1" "${GOT%% *}" "over two lines, and what a comment says does not count"

test_start "real_tests_pass"
while IFS= read -r assertion; do
  printf '%s\nassert_file_exists "$SCRIPT"\n%s\n' "$RUN" "$assertion" >"$CASE"
  lint
  assert_equals "0 hollow tests: 0 of 1 checked" "$GOT" "$assertion"
done <<'ASSERTIONS'
assert_equals "0" "$rc" "exits 0"
assert_equals "a b" "a c"
assert_contains "Usage" "$out"
assert_file_not_exists "$WORK/left"
assert_true "[[ -f x ]] && grep -q y x" "written"
assert_true "true && false"
  if run; then assert_exit_code 1 "false"; fi
((TESTS_PASSED++)) || true
TESTS_FAILED=$((TESTS_FAILED + 1))
fm_expect_out "ok"
ASSERTIONS
printf 'exec python3 "$SCRIPT_DIR/units.py"\n' >"$CASE"
lint
assert_equals "0 hollow tests: 0 of 1 checked" "$GOT" "a wrapper of a Python test has no assertion"

test_start "an_assertion_nobody_defines_is_named"
printf 'assert_equals "0" "$rc"\n  assert_nothing_at_all "$out" "a b"\nprint_summary\n' >"$CASE"
lint
assert_equals "1" "${GOT%% *}" "it fails: bash only prints that it cannot find it"
assert_contains "calls assert_nothing_at_all, which nothing defines" "$GOT" "by name"
printf 'assert_mine() { assert_equals "$1" "$2"; }\nassert_mine 0 "$rc"\nassert_count=0\nprint_summary\n' >"$CASE"
lint
assert_equals "0 hollow tests: 0 of 1 checked" "$GOT" "one of the test's own, or a variable, is fine"

test_start "a_test_has_to_report_its_result"
printf 'assert_equals "0" "$rc"\n# RESULTS: are not printed\n' >"$CASE"
lint
assert_equals "1 tests/unit/test_case.sh: never prints its result; end it with print_summary" \
  "$(head -n 1 <<<"$GOT")" "the runner would not see a failure"
while IFS= read -r report; do
  printf 'assert_equals "0" "$rc"\n%s\n' "$report" >"$CASE"
  lint
  assert_equals "0 hollow tests: 0 of 1 checked" "$GOT" "$report"
done <<'REPORTS'
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
test_summary
fm_finish
[[ $TESTS_FAILED -eq 0 ]] || exit 1
REPORTS

test_start "only_tests_are_checked"
rm -f "${WORK:?}/tests/unit/test_case.sh"
lint
assert_equals "2" "${GOT%% *}" "a tree without tests is an error, not a pass"
for file in tests/unit/test_a.sh tests/unit/helper.sh tests/framework/test_b.sh tests/unit/fixtures/test_c.sh; do
  echo 'assert_true "true"' >"$WORK/$file"
done
lint
assert_contains "tests/unit/test_a.sh: asserts only" "$GOT" "a test is"
assert_contains "hollow tests: 1 of 1 checked" "$GOT" "a helper, the framework and fixtures are not"
lint tests/unit/helper.sh
assert_equals "1" "${GOT%% *}" "unless named"

test_start "this_tree_has_none"
lint --root "$REPO_ROOT"
assert_equals "0" "${GOT%% *}" "$GOT"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
