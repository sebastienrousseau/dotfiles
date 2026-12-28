#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural test for benches/test_help_gates_wall_clock.sh, run against a
# stand-in repository whose two gates print a RESULTS line and take as long
# as the case needs.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BENCH="$REAL_ROOT/benches/test_help_gates_wall_clock.sh"

# macOS date has no %N; the ratchet itself needs it.
if [[ ! "$(date +%s%N 2>/dev/null)" =~ ^[0-9]+$ ]]; then
  echo "SKIP: date +%N is needed by the ratchet"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/help-gates.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FAKE="$WORK/repo"
mkdir -p "$FAKE/tests/regression"
ln -s "$REAL_ROOT/tests/framework" "$FAKE/tests/framework"
SMOKE="$FAKE/tests/regression/test_dot_subcommand_smoke.sh"
HELP="$FAKE/tests/regression/test_dot_help_flag_universal.sh"

# gate <file> <last-line> [sleep]: a gate that prints that line.
gate() { printf 'sleep %s\necho "%s"\n' "${3:-0}" "$2" >"$1"; }

# ratchet <total-ms> <per-gate-ms>: sets OUT and RC.
ratchet() {
  RC=0
  OUT="$(env REPO_ROOT="$FAKE" HELP_GATES_WALL_CLOCK_MS="$1" HELP_GATES_PER_MAX_MS="$2" \
    bash "$BENCH" 2>&1 </dev/null)" || RC=$?
}
results() { grep '^RESULTS:' <<<"$OUT" | tail -n 1; }

test_start "gates_pass_within_budget"
gate "$SMOKE" "RESULTS:3:3:0"
gate "$HELP" "RESULTS:9:9:0"
ratchet 60000 60000
assert_equals "0|RESULTS:4:4:0" "$RC|$(results)" "four checks pass"
assert_contains "gate_pass_rates" "$OUT" "the pass rate is checked"
assert_contains "total_wall_clock_under_threshold_60000ms" "$OUT" "the budget is in the check's name"
assert_contains "per_gate_under_60000ms_each" "$OUT" "so is the budget per gate"

test_start "gates_failure_and_missing_results"
gate "$SMOKE" "RESULTS:3:1:2"
gate "$HELP" "no results here"
ratchet 60000 60000
assert_equals "1|RESULTS:4:3:1" "$RC|$(results)" "one check fails"
assert_contains "test_dot_subcommand_smoke.sh: 2 failed test_dot_help_flag_universal.sh: no RESULTS: line" \
  "$OUT" "both reasons are listed"

test_start "gates_over_budget"
gate "$SMOKE" "RESULTS:1:1:0" 0.05
gate "$HELP" "RESULTS:1:1:0"
ratchet 1 40
assert_equals "2|RESULTS:4:2:2" "$RC|$(results)" "both budgets fail"
assert_contains "EXCEEDS threshold=1ms" "$OUT" "the total is reported"
assert_true "grep -qE 'each.*: test_dot_subcommand_smoke.sh:[0-9]+ms' <<<\"\$OUT\"" "the slow gate is named"

test_start "gates_missing_file_stops_the_run"
rm -f "$HELP"
ratchet 60000 60000
assert_equals "1|RESULTS:1:0:1" "$RC|$(results)" "nothing is timed without both gates"
assert_contains "missing tests/regression/test_dot_help_flag_universal.sh" "$OUT" "the missing gate is named"

print_summary
