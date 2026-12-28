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

WORKFLOWS="$REPO_ROOT/.github/workflows"

# jobs FILE: its jobs. needs FILE JOB: what the job waits for. One per line.
jobs() { awk '/^jobs:/ { on = 1; next } on && /^  [a-z][a-z0-9-]*:/ { gsub(/[ :]/, ""); print }' "$1" | LC_ALL=C sort; }
needs() {
  awk -v job="  $2:" '
    $0 == job { on = 1; next }
    on && /^  [a-z]/ { exit }
    on && /^    needs:/ { list = 1 }
    list { gsub(/needs:|[][, ]+/, " "); n = split($0, names, " "); for (i = 1; i <= n; i++) print names[i] }
    list && /\]/ { exit }
  ' "$1" | grep -E '^[a-z][a-z0-9-]*$' | LC_ALL=C sort
}
# run_of FILE STEP: the script of a step.
run_of() {
  awk -v step="      - name: $2" '
    $0 == step { on = 1; next }
    on && /^        run: \|/ { body = 1; next }
    body && /^ {0,9}[^ ]/ { exit }
    body { sub(/^          /, ""); print }
  ' "$1"
}

test_start "merge_gate_waits_for_every_job_of_its_workflow"
unseen="$(LC_ALL=C comm -23 <(jobs "$WORKFLOWS/ci-enforced.yml") <(needs "$WORKFLOWS/ci-enforced.yml" merge-gate) | tr '\n' ' ')"
assert_equals "merge-gate nightly " "$unseen" "all but itself and the nightly jobs"

test_start "coverage_contracts_and_speed_are_among_them"
for name in coverage core-contracts perf-baseline dot-cli-bench; do
  assert_equals "1" "$(grep -c "^    uses: ./.github/workflows/$name.yml\$" "$WORKFLOWS/ci-enforced.yml")" "$name.yml is called"
  assert_equals "0" "$(grep -c '^  pull_request:' "$WORKFLOWS/$name.yml")" "and does not run a second time by itself"
  # In a called workflow github.workflow is the caller, whose run a shared
  # group would cancel.
  assert_equals "0" "$(grep -c 'group:.*github\.workflow ' "$WORKFLOWS/$name.yml")" "and cannot cancel its caller"
done

test_start "a_release_is_rehearsed_before_it_can_merge"
assert_equals "1" "$(grep -c "^    uses: ./.github/workflows/install-routes.yml\$" "$WORKFLOWS/ci-enforced.yml")" "install-routes.yml is called"
for name in install-routes release-package-dot; do
  assert_equals "1" "$(grep -c "^    uses: ./.github/workflows/release-build.yml\$" "$WORKFLOWS/$name.yml")" "$name.yml works on what release-build.yml builds"
done
assert_equals "0" "$(grep -c '^  pull_request:' "$WORKFLOWS/install-routes.yml")" "and does not run a second time by itself"
assert_equals "0" "$(grep -c 'group:.*github\.workflow ' "$WORKFLOWS/install-routes.yml")" "and cannot cancel its caller"

GATE="$(run_of "$WORKFLOWS/ci-enforced.yml" "All checks passed")"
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

# The other required gate, over every system the CLI is compared on.
CROSS="$(run_of "$WORKFLOWS/cross-platform-test.yml" "Verify cross-platform results")"
cross() { # RECORD CONTAINER COMPARE
  local script="${CROSS//'${{ needs.cli-differential-record.result }}'/$1}"
  script="${script//'${{ needs.cli-differential-container.result }}'/$2}"
  script="${script//'${{ needs.cli-differential-compare.result }}'/$3}"
  RC=0
  OUT="$(bash -c "$(sed 's/\${{ needs\.[a-z-]*\.result }}/success/g' <<<"$script")" 2>&1)" || RC=$?
}
test_start "a_system_that_answers_differently_blocks_the_merge"
cross success success success
assert_equals "0" "$RC" "the same everywhere: $OUT"
cross skipped skipped skipped
assert_equals "0" "$RC" "nothing to compare"
cross success success failure
assert_equals "1" "$RC" "a difference"
cross failure success skipped
assert_equals "1" "$RC" "a system that gave no answers, so that nothing was compared"
assert_contains "failure success skipped" "$OUT" "and it says which"
cross success cancelled skipped
assert_equals "1" "$RC" "a container that never finished"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
