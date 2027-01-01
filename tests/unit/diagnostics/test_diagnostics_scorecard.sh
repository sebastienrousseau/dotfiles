#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

TEST_SCRIPT="$REPO_ROOT/plugins/doctor/libexec/scorecard.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "scorecard_exists"
assert_file_exists "$TEST_SCRIPT" "scorecard.sh should exist"

# A fixture tree whose health/security/perf probes print fixed JSON, so the
# report renders without measuring the host.
FX="$DOTFILES_COV_TMPDIR/scorecard-fx"
mkdir -p "$FX/plugins/doctor/libexec" "$FX/bin"
ln -s "$REPO_ROOT/lib" "$FX/lib"
ln -s "$TEST_SCRIPT" "$FX/plugins/doctor/libexec/scorecard.sh"
trace_as "$FX/plugins/doctor/libexec/scorecard.sh" "$TEST_SCRIPT"
probe() {
  printf '#!/usr/bin/env bash\ncat <<'"'"'JSON'"'"'\n%s\nJSON\n' "$2" >"$FX/plugins/doctor/libexec/$1"
}
probe health.sh '{"score": 60, "warnings": 0, "failures": 2}'
printf '#!/usr/bin/env bash\n[[ "$*" == "security score show --json" ]] && echo '"'"'{"score": 100}'"'"'\n' >"$FX/bin/dot"
probe perf.sh '{"score": 100, "mean_ms": 50, "target_ms": 150}'
printf '#!/usr/bin/env bash\nexit 0\n' >"$FX/bin/chezmoi"
chmod +x "$FX/bin/chezmoi"

test_start "scorecard_health_failure_verdict_stays_on_stdout"
# The Health verdict is a result row: stdout, not stderr (ui_fail).
sc_rc=0
sc_out="$(NO_COLOR=1 PATH="$FX/bin:$PATH" bash "$FX/plugins/doctor/libexec/scorecard.sh" 2>"$FX/stderr" </dev/null)" || sc_rc=$?
assert_equals "0" "$sc_rc" "the scorecard renders"
assert_contains "Failures detected (run 'dot doctor fix')" "$sc_out" "the failed Health verdict is on stdout"
assert_equals "0" "$(grep -v '^+' "$FX/stderr" | grep -c 'Failures detected' || true)" "and not on stderr"

# run_sc: the fixture scorecard; stdout in sc_out, status in sc_rc.
run_sc() {
  sc_rc=0
  sc_out="$(NO_COLOR=1 PATH="$FX/bin:$PATH" bash "$FX/plugins/doctor/libexec/scorecard.sh" 2>&1 </dev/null)" || sc_rc=$?
}

test_start "scorecard_health_verdict_follows_warnings"
probe health.sh '{"score": 100, "warnings": 0, "failures": 0}'
run_sc
assert_contains "All checks passing" "$sc_out" "no warnings and no failures pass"
probe health.sh '{"score": 90, "warnings": 1, "failures": 0}'
run_sc
assert_contains "Warnings detected (run 'dot doctor fix')" "$sc_out" "one warning is a warning"

test_start "scorecard_reports_when_chezmoi_cannot_compare"
# A template error: the report is wanted then most of all.
printf '#!/usr/bin/env bash\necho "chezmoi: template: \\"x\\" fails" >&2\nexit 1\n' >"$FX/bin/chezmoi"
run_sc
assert_equals "0" "$sc_rc" "the scorecard still renders"
assert_contains "100/100" "$sc_out" "with the scores"
assert_contains "unknown" "$sc_out" "the drift is unknown, not 0"
assert_contains 'chezmoi: template: "x" fails' "$sc_out" "and the reason is shown"
json="$(PATH="$FX/bin:$PATH" bash "$FX/plugins/doctor/libexec/scorecard.sh" --json 2>/dev/null </dev/null)"
assert_equals 'None chezmoi: template: "x" fails' \
  "$(python3 -c 'import json,sys; d=json.load(sys.stdin)["drift"]; print(d["count"], d["error"])' <<<"$json")" \
  "the JSON is valid and says so too"
printf '#!/usr/bin/env bash\nprintf " M .a\\n M .b\\n"\n' >"$FX/bin/chezmoi"
run_sc
assert_contains "2 file(s)" "$sc_out" "two changed files are counted"

test_start "scorecard_fails_without_a_probe_document"
probe health.sh ''
run_sc
assert_equals "1" "$sc_rc" "an empty probe document fails the scorecard"
assert_contains "failed to collect JSON metrics" "$sc_out" "and says why"

test_start "scorecard_needs_python"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"
dot_fixture_basebin "$FX/base"
sc_rc=0
sc_out="$(NO_COLOR=1 PATH="$FX/base" bash "$FX/plugins/doctor/libexec/scorecard.sh" 2>&1 </dev/null)" || sc_rc=$?
assert_equals "1" "$sc_rc" "it does not guess without it"
assert_contains "python3" "$sc_out" "and names what is missing"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
