#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Only Merge Gate stops a merge, and it sees only the jobs it waits for: a job
# of its workflow that it does not name runs, fails and lets the merge through.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/config_query.sh"

WORKFLOWS="$REPO_ROOT/.github/workflows"

test_start "merge_gate_waits_for_every_job_of_its_workflow"
unseen="$(config_query "$WORKFLOWS/ci-enforced.yml" '" ".join(sorted(set(d["jobs"]) - set(d["jobs"]["merge-gate"]["needs"])))')"
assert_equals "merge-gate nightly" "$unseen" "all but itself and the nightly jobs"

test_start "coverage_contracts_and_speed_are_among_them"
for name in coverage core-contracts perf-baseline dot-cli-bench; do
  assert_equals "1" "$(config_query "$WORKFLOWS/ci-enforced.yml" '[j.get("uses") for j in d["jobs"].values()].count(args[0])' "./.github/workflows/$name.yml")" "$name.yml is called"
  assert_equals "false" "$(config_query "$WORKFLOWS/$name.yml" '"pull_request" in d["on"]')" "and does not run a second time by itself"
  # In a called workflow github.workflow is the caller, whose run a shared
  # group would cancel.
  assert_equals "false" "$(config_query "$WORKFLOWS/$name.yml" '"github.workflow " in str((d.get("concurrency") or {}).get("group", ""))')" "and cannot cancel its caller"
done

GATE="$(workflow_run "$WORKFLOWS/ci-enforced.yml" merge-gate "All checks passed")"
gate() {
  RC=0
  OUT="$(RESULTS="$1" bash -c "$GATE" 2>&1)" || RC=$?
}
test_start "a_failed_or_cancelled_job_blocks_the_merge"
gate '{"coverage":{"result":"success"},"perf-baseline":{"result":"skipped"}}'
assert_equals "0" "$RC" "passed or not needed: $OUT"
for result in failure cancelled; do
  gate '{"coverage":{"result":"'"$result"'"},"test-unit":{"result":"success"}}'
  assert_equals "1" "$RC" "$result"
  assert_contains "coverage: $result" "$OUT" "and it is named"
done

# The other required gate, over the three systems.
CROSS="$(workflow_run "$WORKFLOWS/cross-platform-test.yml" gate "Verify cross-platform results")"
cross() { # RECORD COMPARE
  local script="${CROSS//'${{ needs.cli-differential-record.result }}'/$1}"
  script="${script//'${{ needs.cli-differential-compare.result }}'/$2}"
  RC=0
  OUT="$(bash -c "$(sed 's/\${{ needs\.[a-z-]*\.result }}/success/g' <<<"$script")" 2>&1)" || RC=$?
}
test_start "a_system_that_answers_differently_blocks_the_merge"
cross success success
assert_equals "0" "$RC" "the same everywhere: $OUT"
cross skipped skipped
assert_equals "0" "$RC" "nothing to compare"
cross success failure
assert_equals "1" "$RC" "a difference"
cross failure skipped
assert_equals "1" "$RC" "a system that gave no answers, so that nothing was compared"
assert_contains "failure skipped" "$OUT" "and it says which"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
