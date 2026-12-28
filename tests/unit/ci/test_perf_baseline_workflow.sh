#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Regression test for #1526: verify .github/workflows/perf-baseline.yml only
# restores canonical schedule/workflow_dispatch baselines and never records,
# uploads, or opens regression issues on pull_request or push events.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/perf-wf.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

WORKFLOW="$REPO_ROOT/.github/workflows/perf-baseline.yml"
RUN_FILTER="$(sed -n "s/^[[:space:]]*run_filter='\(.*\)'$/\1/p" "$WORKFLOW")"

test_start "restore_filter_ignores_pr_and_push_runs"
assert_not_equals "" "$RUN_FILTER" "extracts run_filter from perf-baseline.yml"
cat >"$WORK/runs.json" <<'JSON'
[
  {"databaseId": 1001, "event": "pull_request"},
  {"databaseId": 1002, "event": "push"},
  {"databaseId": 1003, "event": "schedule"},
  {"databaseId": 1004, "event": "workflow_dispatch"}
]
JSON
selected="$(jq -r "$RUN_FILTER" "$WORK/runs.json" | paste -sd, -)"
assert_equals "1003,1004" "$selected" "selects only schedule and workflow_dispatch baseline runs"

test_start "mutation_steps_never_fire_on_pull_request_or_push"
python3 - "$WORKFLOW" <<'PY'
import pathlib, re, sys

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
steps = {}
cur_name = None
for line in text.splitlines():
    m_name = re.match(r"^\s*-\s+name:\s+(.+)$", line)
    if m_name:
        cur_name = m_name.group(1).strip()
        continue
    m_if = re.match(r"^\s*if:\s+(.+)$", line)
    if m_if and cur_name and cur_name not in steps:
        steps[cur_name] = m_if.group(1).strip()

def eval_if(expr: str, event: str, reg_count: str = "2") -> bool:
    py = (
        expr.replace("github.event_name", repr(event))
        .replace("steps.ab.outputs.regression_count", repr(reg_count))
        .replace("&&", " and ")
        .replace("||", " or ")
    )
    return bool(eval(py, {"__builtins__": {}}, {}))

for step_name in ("Open regression issue", "Record new baseline", "Upload new baseline artifact"):
    assert step_name in steps, f"missing if: on {step_name}"
    expr = steps[step_name]
    assert not eval_if(expr, "pull_request"), f"{step_name} fired on pull_request: {expr}"
    assert not eval_if(expr, "push"), f"{step_name} fired on push: {expr}"
    assert eval_if(expr, "schedule"), f"{step_name} did not fire on schedule: {expr}"
    assert eval_if(expr, "workflow_dispatch"), f"{step_name} did not fire on workflow_dispatch: {expr}"
PY
assert_equals 0 $? "issue creation and baseline upload fire only on schedule and workflow_dispatch"

test_start "regressions_come_from_the_same_runner_ab"
workflow_text="$(cat "$WORKFLOW")"
assert_contains "tools/ci/perf-ab-shells.sh" "$workflow_text" "A/B step runs the isolated comparison"
assert_contains "perf.sh --json --no-baseline-check" "$workflow_text" "raw timings are not compared across runners"
assert_not_contains "steps.measure.outputs" "$workflow_text" "no step gates on cross-runner timings"

# The A/B step itself, run with a stand-in for git and for the comparison.
awk '/- name: Same-runner interleaved A\/B/ { step = 1 }
  step && /^        run: \|/ { body = 1; next }
  body && !/^          / && NF { exit }
  body { print substr($0, 11) }' "$WORKFLOW" >"$WORK/step.sh"
mkdir -p "$WORK/stubs" "$WORK/tree/tools/ci"
printf '#!/bin/sh\nexit 0\n' >"$WORK/stubs/git"
cp "$WORK/stubs/git" "$WORK/stubs/pwsh"
chmod +x "${WORK:?}/stubs/git" "${WORK:?}/stubs/pwsh"
# shellcheck disable=SC2016
printf '%s\n' 'shift 3; echo "$* ${MAX_RATIO:-default}" >"$RUNNER_TEMP/shells"; exit "$AB_RC"' \
  >"$WORK/tree/tools/ci/perf-ab-shells.sh"

# ab_step <weekly> <status of the comparison>: runs the step; sets rc.
ab_step() {
  rc=0
  (cd "$WORK/tree" && PATH="$WORK/stubs:$PATH" RUNNER_TEMP="$WORK" GITHUB_WORKSPACE="$WORK/tree" \
    GITHUB_OUTPUT="$WORK/output" WEEKLY="$1" BASE_SHA=abc AB_RC="$2" bash "$WORK/step.sh" >/dev/null 2>&1) || rc=$?
}

test_start "a_pull_request_compares_every_shell"
ab_step false 1
assert_equals "zsh bash fish pwsh default" "$(cat "$WORK/shells")" "all four shells"
assert_equals 1 "$rc" "and a slower one fails it"

test_start "a_weekly_run_compares_them_by_a_lower_limit"
ab_step true 2
assert_equals "zsh bash fish pwsh 1.10" "$(cat "$WORK/shells")" "all four shells"
assert_equals 2 "$rc" "no measurement fails it"

print_summary
