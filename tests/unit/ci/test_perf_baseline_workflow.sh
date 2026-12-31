#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# perf-baseline.yml takes its baseline from weekly and hand-started runs only,
# and only those record one or open an issue (#1526). Its steps are run here
# with stand-ins for gh, git and the comparison.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/config_query.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/perf-wf.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
STEP_DIR="$WORK/step"
WORKFLOW="$REPO_ROOT/.github/workflows/perf-baseline.yml"
export CALLS="$WORK/calls"
mkdir -p "$STEP_DIR" "$WORK/stubs" "$WORK/home" "$WORK/run/tools/ci"
cat >"$WORK/stubs/gh" <<'SH'
#!/bin/sh
# Run 1003 has no artifact any more.
case "$2" in
  list) cat <<'JSON'
[{"databaseId": 1001, "event": "pull_request", "headSha": "a1"},
 {"databaseId": 1002, "event": "push", "headSha": "a2"},
 {"databaseId": 1003, "event": "schedule", "headSha": "a3"},
 {"databaseId": 1004, "event": "workflow_dispatch", "headSha": "a4"},
 {"databaseId": 1005, "event": "schedule", "headSha": "a5"}]
JSON
    ;;
  download)
    echo "$3" >>"$CALLS"
    [ "$3" != 1003 ] || exit 1
    echo '{}' >"$HOME/.cache/dotfiles/perf-baseline.json"
    ;;
esac
SH
printf '#!/bin/sh\necho "git $*" >>"$CALLS"\n' >"$WORK/stubs/git"
cp "$WORK/stubs/git" "$WORK/stubs/pwsh"
chmod +x "$WORK/stubs/gh" "$WORK/stubs/git" "$WORK/stubs/pwsh"
cat >"$WORK/run/tools/ci/perf-ab-shells.sh" <<'SH'
shift 2
echo '{"regression_count": 2}' >"$1"
shift
echo "ab $* ${MAX_RATIO:-default}" >>"$CALLS"
exit "$AB_RC"
SH
cd "$WORK/run"
PATH="$WORK/stubs:$PATH"

# step NAME [VAR=value...]: run it, then print its result and its outputs.
step() {
  : >"$CALLS"
  : >"$STEP_DIR/output"
  workflow_step "$WORKFLOW" baseline "$@"
}

test_start "baseline_comes_from_a_weekly_or_hand_started_run"
step "Restore previous baseline" HOME="$WORK/home" GH_TOKEN=none
assert_equals "0" "$RC" "it runs: $OUT"
assert_equals "1003 1004" "$(xargs <"$CALLS")" "newest first, until one still has its file; never a pull request's or a push's"
assert_equals "base_sha=a4 has_baseline=true" "$(xargs <"$STEP_DIR/output")" "and its commit is what this run is compared with"

test_start "pull_request_is_compared_with_main_and_fails"
export AB_RC=1
step "Same-runner interleaved A/B" WEEKLY=false BASE_SHA=
assert_equals "1" "$RC" "a slower startup stops it"
assert_contains "git fetch --no-tags --depth=1 origin main" "$(cat "$CALLS")" "with main as the base"
assert_contains "ab zsh bash fish pwsh default" "$(cat "$CALLS")" "in every shell"

test_start "weekly_run_is_compared_with_the_last_and_reports"
step "Same-runner interleaved A/B" WEEKLY=true BASE_SHA=a4
assert_equals "0" "$RC" "a slower startup does not stop it"
assert_contains "regression_count=2" "$(cat "$STEP_DIR/output")" "but is counted, for the issue"
assert_contains "origin a4" "$(cat "$CALLS")" "with the last recorded commit as the base"
assert_contains "ab zsh bash fish" "$(cat "$CALLS")" "in every shell"
AB_RC=2
step "Same-runner interleaved A/B" WEEKLY=true BASE_SHA=a4
assert_equals "2" "$RC" "a comparison that could not be made does stop it"
step "Same-runner interleaved A/B" WEEKLY=true BASE_SHA=
assert_equals "0|regression_count=0|" "$RC|$(cat "$STEP_DIR/output")|$(cat "$CALLS")" "a first run has nothing to compare"

# Stand-ins for the targets and for the timing: every shell but SLOW is in time.
mkdir -p "$WORK/run/plugins/doctor/libexec"
echo 'cat "$TARGETS"' >"$WORK/run/plugins/doctor/libexec/perf.sh"
cat >"$WORK/run/tools/ci/perf-ab.py" <<'PY'
import json, os, sys
args = dict(zip(sys.argv[2::2], sys.argv[3::2]))
with open(os.environ["CALLS"], "a") as calls:
    calls.write(f"{args['--cmd']} within {args['--max-ms']}\n")
shell = args["--cmd"].split()[0]
print(json.dumps({"start_ms": len(shell) + 0.5, "runner": 1.2}))
sys.exit(shell == os.environ.get("SLOW"))
PY
export TARGETS="$WORK/targets"
echo '{"shells": {"bash": {"target_ms": 60}, "fish": {"target_ms": 200}, "nu": {"target_ms": 500}, "pwsh": {"target_ms": 600}}}' >"$TARGETS"
# shell_starts: run that step, as step does.
shell_starts() {
  : >"$CALLS"
  : >"$STEP_DIR/summary"
  workflow_step "$WORKFLOW" targets "Shell starts"
}

test_start "each_shell_is_held_to_its_target"
shell_starts
assert_equals "0" "$RC" "all in time: $OUT"
assert_equals "bash -i -c 'exit 0' within 60
fish -i -c 'exit 0' within 200
nu -c 'exit 0' within 500
pwsh -Command 'exit 0' within 600
pwsh -NoProfile -Command 'exit 0' within 60000" "$(cat "$CALLS")" "each with its profile, against the target of perf.sh"
rows="| Start | Median ms | Target ms | Runner factor |
| --- | --- | --- | --- |
| bash -i -c 'exit 0' | 4.5 | 60 | 1.2 |
| fish -i -c 'exit 0' | 4.5 | 200 | 1.2 |
| nu -c 'exit 0' | 2.5 | 500 | 1.2 |
| pwsh -Command 'exit 0' | 4.5 | 600 | 1.2 |
| pwsh -NoProfile -Command 'exit 0' | 4.5 | - | 1.2 |"
assert_equals "$rows" "$(cat "$STEP_DIR/summary")" "the run's summary gives every median"
SLOW=fish shell_starts
assert_equals "1" "$RC" "a slow one fails the step"
assert_equals "$rows" "$(cat "$STEP_DIR/summary")" "and every median is still given"
echo '{"shells": {"bash": {"target_ms": 60}}}' >"$TARGETS"
shell_starts
assert_equals "1" "$RC" "so does one that is not installed"
assert_contains "| nu -c 'exit 0' | not installed | - | - |" "$(cat "$STEP_DIR/summary")" "which the summary names"
assert_contains "| bash -i -c 'exit 0' | 4.5 | 60 | 1.2 |" "$(cat "$STEP_DIR/summary")" "next to the median of the others"

test_start "only_weekly_and_hand_started_runs_record_or_report"
for name in "Open regression issue" "Record new baseline" "Upload new baseline artifact"; do
  assert_equals "schedule workflow_dispatch" "$(config_query "$WORKFLOW" '" ".join(e for e in ("pull_request", "push", "schedule", "workflow_dispatch") if eval(
      next(s["if"] for s in steps("baseline") if s.get("name") == args[0])
      .replace("github.event_name", repr(e)).replace("steps.ab.outputs.regression_count", "\"2\"")
      .replace("&&", "and").replace("||", "or")))' "$name")" "$name"
done

# Two runners differ more than two commits do.
test_start "no_step_depends_on_timings_from_another_runner"
assert_equals "false" "$(config_query "$WORKFLOW" '"steps.measure.outputs" in json.dumps(d["jobs"])')"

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
