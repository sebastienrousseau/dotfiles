#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression for: 125ee036 (P1.37 / F8)
# Regression: guard the test-framework invariant `TESTS_RUN == TESTS_PASSED + TESTS_FAILED`
# without re-running every regression suite (~147 s wasted per pass).
# When INVARIANT_RESULTS_DIR is provided by test_runner.sh, every recorded
# regression RESULTS: line is checked directly. Always verifies that
# test_runner.sh with DOT_CHECK_RESULTS_INVARIANT=1 accepts a balanced fixture
# and rejects a miscounted fixture (RESULTS:1:2:0).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-inv.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/tests/unit"
cp -R "$REPO_ROOT/tests/framework" "$WORK/tests/framework"
cat >"$WORK/tests/unit/test_balanced.sh" <<'SH'
#!/usr/bin/env bash
echo "RESULTS:2:2:0"
SH
cat >"$WORK/tests/unit/test_miscounted.sh" <<'SH'
#!/usr/bin/env bash
echo "RESULTS:1:2:0"
SH
chmod +x "$WORK/tests/unit/test_balanced.sh" "$WORK/tests/unit/test_miscounted.sh"

test_start "runner_accepts_balanced_results_invariant"
DOT_CHECK_RESULTS_INVARIANT=1 bash "$WORK/tests/framework/test_runner.sh" --unit-only balanced >/dev/null 2>&1
assert_equals 0 $? "balanced fixture (RESULTS:2:2:0) passes"

test_start "runner_rejects_miscounted_results_invariant"
out="$(DOT_CHECK_RESULTS_INVARIANT=1 bash "$WORK/tests/framework/test_runner.sh" --unit-only miscounted 2>&1)"
rc=$?
assert_equals 1 "$rc" "miscounted fixture (RESULTS:1:2:0) fails"
assert_contains "RESULTS invariant broken" "$out" "failure message names the invariant"

if [[ -n "${INVARIANT_RESULTS_DIR:-}" && -d "$INVARIANT_RESULTS_DIR" ]]; then
  for out_file in "$INVARIANT_RESULTS_DIR"/test_*.sh.out; do
    [[ -f "$out_file" ]] || continue
    suite_name="$(basename "$out_file" .out)"
    [[ "$suite_name" == "test_test_framework_invariants.sh" ]] && continue
    test_start "recorded_invariant_${suite_name%.sh}"
    results="$(grep -oE 'RESULTS:[0-9]+:[0-9]+:[0-9]+' "$out_file" | tail -1 || true)"
    if [[ -z "$results" ]]; then
      assert_equals "RESULTS:..." "" "$suite_name emitted no RESULTS line"
      continue
    fi
    IFS=':' read -r _ run passed failed <<<"$results"
    assert_equals "$run" "$((passed + failed))" "$suite_name: $run == $passed + $failed"
  done
fi

echo "RESULTS:$((TESTS_PASSED + TESTS_FAILED)):$TESTS_PASSED:$TESTS_FAILED"
exit "$TESTS_FAILED"
