#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/check-regression-traceability.sh on real files: a test under
# tests/regression/ passes only with a "Regression for:" line in its first
# 15 lines, and anything outside tests/regression/ is not checked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-regression-traceability.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/trace.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tests/regression" "$WORK/tests/unit"

# check FILE...: run the check on FILEs from $WORK. Sets RC and OUT.
check() {
  RC=0
  OUT="$(cd "$WORK" && bash "$CHECK" "$@" 2>&1)" || RC=$?
}

printf '#!/usr/bin/env bash\n# Regression for: GH-1234\ntrue\n' >"$WORK/tests/regression/test_traced.sh"
printf '#!/usr/bin/env bash\n# A test with no trace line.\ntrue\n' >"$WORK/tests/regression/test_untraced.sh"
printf '#!/usr/bin/env bash\ntrue\n' >"$WORK/tests/unit/test_unit.sh"

test_start "a_traced_regression_test_passes"
check tests/regression/test_traced.sh
assert_equals "0" "$RC" "exit 0"
assert_equals "" "$OUT" "and reports nothing"

test_start "an_untraced_regression_test_fails"
check tests/regression/test_untraced.sh
assert_equals "1" "$RC" "exit 1"
assert_contains "MISSING trace header: tests/regression/test_untraced.sh" "$OUT" "names the file"
assert_contains "# Regression for: pre-history" "$OUT" "and shows the accepted forms"

test_start "with_no_file_every_tracked_regression_test_is_checked"
git -C "$WORK" init -q
git -C "$WORK" add tests/regression/test_traced.sh
check
assert_equals "0" "$RC" "the tracked ones are traced"
git -C "$WORK" add tests/regression/test_untraced.sh
check
assert_equals "1" "$RC" "one that is not fails the run"
assert_contains "MISSING trace header: tests/regression/test_untraced.sh" "$OUT" "and is named"

test_start "a_file_outside_tests_regression_is_not_checked"
check tests/unit/test_unit.sh
assert_equals "0" "$RC" "exit 0"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
