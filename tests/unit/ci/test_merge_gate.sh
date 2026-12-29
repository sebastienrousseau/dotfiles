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
for name in coverage core-contracts perf-baseline dot-cli-bench drill-newcomer; do
  assert_equals "1" "$(config_query "$WORKFLOWS/ci-enforced.yml" '[j.get("uses") for j in d["jobs"].values()].count(args[0])' "./.github/workflows/$name.yml")" "$name.yml is called"
  assert_equals "false" "$(config_query "$WORKFLOWS/$name.yml" '"pull_request" in d["on"]')" "and does not run a second time by itself"
  # In a called workflow github.workflow is the caller, whose run a shared
  # group would cancel.
  assert_equals "false" "$(config_query "$WORKFLOWS/$name.yml" '"github.workflow " in str((d.get("concurrency") or {}).get("group", ""))')" "and cannot cancel its caller"
done

test_start "a_release_is_rehearsed_before_it_can_merge"
calls() { config_query "$WORKFLOWS/$1" '[j.get("uses") for j in d["jobs"].values()].count(args[0])' "./.github/workflows/$2"; }
assert_equals "1" "$(calls ci-enforced.yml install-routes.yml)" "install-routes.yml is called"
for name in install-routes release-package-dot; do
  assert_equals "1" "$(calls "$name.yml" release-build.yml)" "$name.yml works on what release-build.yml builds"
done
assert_equals "false" "$(config_query "$WORKFLOWS/install-routes.yml" '"pull_request" in d["on"]')" "and does not run a second time by itself"
assert_equals "false" "$(config_query "$WORKFLOWS/install-routes.yml" '"github.workflow " in str((d.get("concurrency") or {}).get("group", ""))')" "and cannot cancel its caller"

test_start "an_upgrade_is_part_of_the_rehearsal"
assert_equals "macos-latest ubuntu-latest / clone mise" \
  "$(config_query "$WORKFLOWS/install-routes.yml" '" / ".join(" ".join(sorted(d["jobs"]["upgrade"]["strategy"]["matrix"][k])) for k in ("os", "way"))')" \
  "both systems, both ways to install"
assert_contains "tools/ci/drill-upgrade.sh" "$(workflow_run "$WORKFLOWS/install-routes.yml" upgrade "Install the last release, use it and update it")" "with the drill"

test_start "the_whole_suite_passes_on_macos_before_a_release"
assert_equals "1" "$(calls ci-enforced.yml flake-detector.yml)" "flake-detector.yml is called"
assert_equals "false" "$(config_query "$WORKFLOWS/flake-detector.yml" '"pull_request" in d["on"]')" "and does not run a second time by itself"
assert_equals "false" "$(config_query "$WORKFLOWS/flake-detector.yml" '"github.workflow " in str((d.get("concurrency") or {}).get("group", ""))')" "and cannot cancel its caller"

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

# The other required gate, over every system the CLI is compared on.
CROSS="$(workflow_run "$WORKFLOWS/cross-platform-test.yml" gate "Verify cross-platform results")"
cross() { # RECORD CONTAINER COMPARE [WSL]
  local script="${CROSS//'${{ needs.cli-differential-record.result }}'/$1}"
  script="${script//'${{ needs.cli-differential-container.result }}'/$2}"
  script="${script//'${{ needs.cli-differential-compare.result }}'/$3}"
  script="${script//'${{ needs.cli-differential-wsl.result }}'/${4:-success}}"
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
assert_contains "failure success success skipped" "$OUT" "and it says which"
cross success cancelled skipped
assert_equals "1" "$RC" "a container that never finished"
cross success success skipped failure
assert_equals "1" "$RC" "a WSL that gave no answers"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
