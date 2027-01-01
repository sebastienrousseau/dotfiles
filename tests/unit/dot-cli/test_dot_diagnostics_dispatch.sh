#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural coverage for scripts/dot/commands/diagnostics.sh — the `dot`
# diagnostics dispatcher. Every arm hands off with `exec bash <script>`,
# `exec chezmoi …` or `exec python3 …`, so the suite puts a
# recording stub for each of those first on PATH and asserts *what the
# dispatcher handed off to*. The dispatcher itself is started through an
# absolute bash path so the stub only ever catches the hand-off.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

DIAG="$REPO_ROOT/scripts/dot/commands/diagnostics.sh"
# The doctor commands moved to the doctor plugin's doctor.sh (P2.1).
DOCTOR="$REPO_ROOT/plugins/doctor/libexec/doctor.sh"
DOCTOR_SUBS="doctor heal health health-check scorecard score perf conflicts snapshot rollback drift benchmark restore load-bench load-bench-pty metrics backup"
REAL_BASH="$(command -v bash)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

BIN="$DOTFILES_COV_TMPDIR/bin"
OUTF="$DOTFILES_COV_TMPDIR/out.txt"
export DISPATCH_LOG="$DOTFILES_COV_TMPDIR/dispatch.log"

# The stub's own shebang must name the real bash by absolute path: a
# `#!/usr/bin/env bash` shebang would resolve back through PATH to the stub
# itself and fork-bomb.
cat >"$BIN/bash" <<STUB
#!$REAL_BASH
printf '%s\n' "\$*" >>"\$DISPATCH_LOG"
exit 0
STUB
cat >"$BIN/python3" <<STUB
#!$REAL_BASH
printf 'python3 %s\n' "\$*" >>"\$DISPATCH_LOG"
exit 0
STUB
cat >"$BIN/chezmoi" <<STUB
#!$REAL_BASH
printf 'chezmoi %s\n' "\$*" >>"\$DISPATCH_LOG"
exit 0
STUB
chmod +x "$BIN/bash" "$BIN/python3" "$BIN/chezmoi"

# diag <args…> — run the module that owns the subcommand (doctor.sh or
# diagnostics.sh) via the real bash, capture stdout+status.
diag() {
  local module="$DIAG"
  [[ " $DOCTOR_SUBS " != *" ${1:-} "* ]] || module="$DOCTOR"
  : >"$DISPATCH_LOG"
  "$REAL_BASH" "$module" "$@" >"$OUTF" </dev/null
  RC=$?
  return 0
}
out_has() { assert_file_contains "$OUTF" "$1" "${2:-output contains $1}"; }
# handed_to <needle> — assert the dispatcher exec'd the expected target.
handed_to() { assert_file_contains "$DISPATCH_LOG" "$1" "hands off to $1"; }

test_start "script_exists_and_parses"
assert_file_exists "$DIAG" "diagnostics.sh must exist"
assert_true "bash -n '$DIAG'" "valid bash syntax"

test_start "help_lists_the_commands"
diag --help
assert_equals 0 "$RC" "rc"
out_has "Usage: diagnostics.sh" "usage"
out_has "verify, chaos, smoke-test" "command list"

test_start "no_command_prints_usage_and_fails"
diag
assert_equals 1 "$RC" "rc"
out_has "Usage: diagnostics.sh" "usage"

test_start "unknown_command_fails"
diag definitely-not-a-command
assert_equals 1 "$RC" "rc"

# These moved to the security, attest, secret, fleet, top and tool plugins (P2.1).
test_start "moved_commands_are_not_diagnostics_commands"
for sub in security-score attest attestation teleport secret-audit intelligence locks $DOCTOR_SUBS; do
  "$REAL_BASH" "$DIAG" "$sub" >/dev/null 2>&1 </dev/null && rc=0 || rc=$?
  assert_equals 1 "$rc" "$sub is not a diagnostics command"
done

test_start "doctor_prefers_the_unified_doctor"
diag doctor --json
assert_equals 0 "$RC" "rc"
handed_to "plugins/doctor/libexec/doctor-unified.sh --json"

# doctor_from SRC ARGS…: cmd_doctor with the source dir resolving to SRC.
doctor_from() {
  local src="$1"
  shift
  : >"$DISPATCH_LOG"
  # shellcheck disable=SC2016 # the script expands its own positional args
  "$REAL_BASH" -c 'source "$1"; src="$2"; shift 2
    resolve_source_dir() { printf "%s\n" "$src"; }
    cmd_doctor "$@"' _ "$DOCTOR" "$src" "$@" >"$OUTF" 2>&1 </dev/null
  RC=$?
}

test_start "doctor_falls_back_to_the_legacy_doctor"
legacy_src="$DOTFILES_COV_TMPDIR/legacy-src"
mkdir -p "$legacy_src/plugins/doctor/libexec"
: >"$legacy_src/plugins/doctor/libexec/diagnose.sh"
doctor_from "$legacy_src" --json
assert_equals 0 "$RC" "rc"
handed_to "$legacy_src/plugins/doctor/libexec/diagnose.sh --json"
assert_output_not_contains "doctor-unified.sh" "cat '$DISPATCH_LOG'"

test_start "doctor_falls_back_to_chezmoi_doctor"
bare_src="$DOTFILES_COV_TMPDIR/bare-src"
mkdir -p "$bare_src"
doctor_from "$bare_src" --json
assert_equals 0 "$RC" "rc"
handed_to "chezmoi doctor --json"
assert_output_not_contains "$bare_src/scripts" "cat '$DISPATCH_LOG'"

# The command must be one whole word of the list: "doctor heal" ends in a
# listed word and sits inside the list, but is not a command.
test_start "doctor_refuses_a_command_that_is_not_one_word"
"$REAL_BASH" "$DOCTOR" "doctor heal" >"$OUTF" 2>&1 </dev/null && RC=0 || RC=$?
assert_equals 1 "$RC" "rc"
out_has "Unknown doctor command: doctor heal" "refusal"

test_start "drift_hands_off_to_the_drift_dashboard"
diag drift --json
assert_equals 0 "$RC" "rc"
handed_to "plugins/doctor/libexec/drift-dashboard.sh --json"

# Each remaining arm is a one-line `run_script` hand-off; assert the pairing
# of subcommand to target script (and that arguments are forwarded).
run_script_case() {
  local sub="$1" target="$2"
  test_start "${sub//-/_}_hands_off_to_${target##*/}"
  diag "$sub" --flag-forwarded
  assert_equals 0 "$RC" "rc"
  handed_to "$target --flag-forwarded"
}

run_script_case heal plugins/doctor/libexec/heal.sh
run_script_case health plugins/doctor/libexec/health.sh
run_script_case health-check plugins/doctor/libexec/health.sh
run_script_case scorecard plugins/doctor/libexec/scorecard.sh
run_script_case score plugins/doctor/libexec/scorecard.sh
run_script_case perf plugins/doctor/libexec/perf.sh
run_script_case conflicts plugins/doctor/libexec/conflicts.sh
run_script_case snapshot plugins/doctor/libexec/snapshot.sh
run_script_case rollback plugins/doctor/libexec/rollback.sh
run_script_case benchmark plugins/doctor/libexec/benchmark.sh
run_script_case verify plugins/doctor/libexec/verify.sh
run_script_case restore plugins/doctor/libexec/restore.sh
run_script_case chaos scripts/ops/chaos.sh
run_script_case smoke-test plugins/doctor/libexec/smoke-test.sh

test_start "load_bench_runs_from_the_source_tree"
diag load-bench --quick
assert_equals 0 "$RC" "rc"
handed_to "$REPO_ROOT/defaults/dot_local/bin/executable_dot-load-benchmark --quick"

test_start "load_bench_pty_runs_from_the_source_tree"
diag load-bench-pty --quick
assert_equals 0 "$RC" "rc"
handed_to "python3 $REPO_ROOT/bin/dot-load-benchmark-pty --quick"

test_start "load_bench_pty_without_python3"
rm -f "${BIN:?}/python3"
PATH="$BIN:$(host_path_without "$DOTFILES_COV_TMPDIR/nopython" python3)" diag load-bench-pty 2>"$OUTF.err"
assert_equals 1 "$RC" "exits 1"
assert_file_contains "$OUTF.err" "needs python3" "and names what is missing"

test_start "metrics_reports_from_the_local_log"
METRICS="$XDG_STATE_HOME/dot/shell/log.jsonl" # log.v1 metric events
mkdir -p "$(dirname "$METRICS")"
printf '%s\n' '{"schema":"cli/log.v1","time":"2026-01-01T00:00:00Z","level":"info","domain":"shell","event":"metric","data":{"name":"shell_startup_mean","value":"42","unit":"ms"}}' >"$METRICS"
diag metrics 5
assert_equals 0 "$RC" "rc"
out_has "Recent Metrics" "header"
out_has "shell_startup_mean" "metric row"

# in_source DIR FUNCTION ARGS...: a function of doctor.sh whose source is DIR.
in_source() {
  : >"$DISPATCH_LOG"
  "$REAL_BASH" -c 'dir="$2"; source "$1"; resolve_source_dir() { printf "%s\n" "$dir"; }; "${@:3}"' _ \
    "$DOCTOR" "$@" >"$OUTF" 2>&1 </dev/null
  RC=$?
}

test_start "drift_asks_chezmoi_when_the_source_has_no_dashboard"
mkdir -p "$DOTFILES_COV_TMPDIR/bare"
in_source "$DOTFILES_COV_TMPDIR/bare" cmd_drift --json
assert_equals 0 "$RC" "rc"
handed_to "chezmoi status --json"

test_start "metrics_without_a_source_fails"
in_source "" cmd_metrics
assert_equals 1 "$RC" "rc"
out_has "Dotfiles source not found." "and says why"

test_start "the_banner_names_the_right_area"
# An SDK that prints the banner here too: the real one wants a terminal.
SDK="$DOTFILES_COV_TMPDIR/sdk"
mkdir -p "$SDK"
ln -s "$REPO_ROOT/lib/dot/"* "$SDK/"
rm "${SDK:?}/sdk.sh"
printf 'source "%s"\ndot_ui_command_banner() { echo "banner: $1"; }\n' "$REPO_ROOT/lib/dot/sdk.sh" >"$SDK/sdk.sh"
export DOT_SDK="$SDK"
diag backup
handed_to "plugins/doctor/libexec/backup.sh"
out_has "banner: Security" "a backup is a matter of security"
diag snapshot
out_has "banner: Diagnostics" "a snapshot is not"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
