#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Wall-clock ratchet for the help / route gate suite.
#
# Two regression tests exercise the dispatcher's static tables end
# to end:
#   * test_dot_subcommand_smoke.sh — routes → backing module + help
#   * test_dot_help_flag_universal.sh — every command answers --help
#
# Their combined runtime is checked here so if either regresses
# (e.g. a new command adds a slow help path or the smoke test starts
# spawning a sandbox per command), CI catches it before the whole
# regression suite balloons.
#
# Threshold: 20000ms across both gate scripts. Baseline on the
# reference machine (2026-08-29): ~1500ms. 13x headroom is
# intentional — CI runners are slower and the sandbox chmod +
# XDG init in the smoke test adds variance.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
# The assertions framework lives under tests/, not beside this file. benches/
# is a sibling of tests/, so `$SCRIPT_DIR/../framework` resolves to
# `<repo>/framework`, which does not exist — this script has been dying on
# its own second line, and nothing in CI ran it, so nothing said so. Address
# it from the repository root instead.
source "$REPO_ROOT/tests/framework/assertions.sh"

GATES=(
  tests/regression/test_dot_subcommand_smoke.sh
  tests/regression/test_dot_help_flag_universal.sh
)

# THESE TWO NUMBERS HAVE NEVER BEEN MEASURED AGAINST.
#
# They were written in #1034 alongside this file, and `git log -S
# test_help_gates_wall_clock -- .github/` returns nothing: no workflow has
# ever invoked this script, on any runner, ever. It then moved to benches/
# in #1058, which broke its framework path, so from that point it could not
# even start.
#
# CI now runs it in the Benchmark job as ADVISORY (continue-on-error), so
# real figures get logged without gating on a guess. Once a few runs have
# reported, set these from the observed medians with headroom and make it
# enforcing.
#
# For reference, a local run on a machine at load average ~11 measured
# 120624ms total with test_dot_help_flag_universal.sh at 63646ms — which
# says more about the load than about the gate, and is exactly why the
# number needs to come from CI rather than from here.
THRESHOLD_MS="${HELP_GATES_WALL_CLOCK_MS:-20000}"
PER_GATE_MAX_MS="${HELP_GATES_PER_MAX_MS:-15000}"

# report_pass [detail] / report_fail <detail>: the verdict of $CURRENT_TEST.
report_pass() {
  ((TESTS_PASSED++)) || true
  printf '  \033[0;32m✓\033[0m %s%s\n' "$CURRENT_TEST" "${1:+: $1}"
}
report_fail() {
  ((TESTS_FAILED++)) || true
  printf '  \033[0;31m✗\033[0m %s: %s\n' "$CURRENT_TEST" "$1"
}

print_results() {
  printf 'RESULTS:%d:%d:%d\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
}

# time_gates <gate>...: milliseconds those gates take, one after the other.
time_gates() {
  local g start_ns end_ns
  start_ns=$(date +%s%N)
  for g in "$@"; do
    bash "$REPO_ROOT/$g" >/dev/null 2>&1 || true
  done
  end_ns=$(date +%s%N)
  echo $(((end_ns - start_ns) / 1000000))
}

# Without every gate file there is nothing to time: ends the run.
check_gate_files() {
  local g missing=()
  test_start "all_gate_files_present"
  for g in "${GATES[@]}"; do
    [[ -f "$REPO_ROOT/$g" ]] || missing+=("$g")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    report_fail "missing ${missing[*]}"
    print_results
    exit 1
  fi
  report_pass
}

# gate_failure <gate>: why the gate does not count as passing, or nothing.
gate_failure() {
  local g="$1" out results_line fail
  out="$(bash "$REPO_ROOT/$g" 2>&1 || true)"
  results_line="$(printf '%s\n' "$out" | grep '^RESULTS:' | tail -1 || true)"
  if [[ -z "$results_line" ]]; then
    echo "$(basename "$g"): no RESULTS: line"
    return 0
  fi
  IFS=: read -r _ _ _ fail <<<"$results_line"
  if ((${fail:-0} != 0)); then
    echo "$(basename "$g"): $fail failed"
  fi
}

check_pass_rates() {
  local g why fail_summary=()
  test_start "gate_pass_rates"
  for g in "${GATES[@]}"; do
    why="$(gate_failure "$g")"
    [[ -z "$why" ]] || fail_summary+=("$why")
  done
  if [[ ${#fail_summary[@]} -eq 0 ]]; then
    report_pass "both gates pass"
  else
    report_fail "${fail_summary[*]}"
  fi
}

check_total_time() {
  local elapsed_ms
  test_start "total_wall_clock_under_threshold_${THRESHOLD_MS}ms"
  elapsed_ms="$(time_gates "${GATES[@]}")"
  if ((elapsed_ms <= THRESHOLD_MS)); then
    report_pass "elapsed=${elapsed_ms}ms"
  else
    report_fail "elapsed=${elapsed_ms}ms EXCEEDS threshold=${THRESHOLD_MS}ms"
  fi
}

check_time_per_gate() {
  local g ms slow=()
  test_start "per_gate_under_${PER_GATE_MAX_MS}ms_each"
  for g in "${GATES[@]}"; do
    ms="$(time_gates "$g")"
    ((ms <= PER_GATE_MAX_MS)) || slow+=("$(basename "$g"):${ms}ms")
  done
  if [[ ${#slow[@]} -eq 0 ]]; then
    report_pass
  else
    report_fail "${slow[*]}"
  fi
}

check_gate_files
check_pass_rates
check_total_time
check_time_per_gate

printf '\n  Tests: %d  \033[0;32mPassed: %d\033[0m  \033[0;31mFailed: %d\033[0m\n' \
  "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
print_results
exit "$TESTS_FAILED"
