#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The two benchmark scripts that people run by hand: regression_check.sh
# compares the newest results with the baseline, stress_test.sh calls a
# function many times.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bench-tools.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# check: regression_check.sh on $WORK/results. Sets OUT and RC.
check() {
  RC=0
  OUT="$(RESULTS_DIR="$WORK/results" bash "$REPO_ROOT/benches/regression_check.sh" 2>&1)" || RC=$?
}
# results FILE METRIC VALUE...: one line for each pair.
results() {
  local file="$WORK/results/$1"
  shift
  : >"$file"
  while [[ $# -gt 0 ]]; do
    printf '{"metric": "%s", "value": %s}\n' "$1" "$2" >>"$file"
    shift 2
  done
}

if command -v jq >/dev/null 2>&1; then
  test_start "regression_check_needs_results"
  check
  assert_equals 0 "$RC" "nothing to compare is no regression"
  assert_contains "Run benchmark_runner.sh first" "$OUT" "it says where results come from"

  test_start "regression_check_needs_a_baseline"
  mkdir -p "$WORK/results"
  results benchmark_1.json zsh 100
  check
  assert_equals 0 "$RC" "a first run has none"
  assert_contains "No baseline found" "$OUT" "which is said"

  test_start "regression_check_reads_the_newest_results"
  results baseline.json zsh 100 fish 100 free 0
  results benchmark_1.json zsh 500
  touch -t 202001010000 "$WORK/results/benchmark_1.json"
  results benchmark_2.json zsh 120 fish 80 free 7 new 5
  echo >>"$WORK/results/benchmark_2.json"
  check
  assert_equals 0 "$RC" "20% more is within the limit"
  assert_contains "Latest results: $WORK/results/benchmark_2.json" "$OUT" "not the old ones"
  assert_contains "OK: zsh within threshold (baseline: 100, current: 120, change: 20%)" "$OUT" "zsh"
  assert_contains "change: -20%" "$OUT" "fish got faster"
  assert_not_contains "free" "$OUT" "a baseline of 0 has no percentage"
  assert_not_contains "new" "$OUT" "and a new measure no baseline"
  assert_contains "No regressions detected." "$OUT" "so all is well"

  # The first one ended the script, and the count was never shown.
  test_start "regression_check_reports_every_regression"
  results benchmark_2.json zsh 121 fish 200
  check
  assert_equals 1 "$RC" "a regression fails"
  assert_contains "REGRESSION: zsh increased by 21% (baseline: 100ms, current: 121ms)" "$OUT" "zsh"
  assert_contains "REGRESSION: fish increased by 100%" "$OUT" "and fish after it"
  assert_contains "Found 2 regression(s)!" "$OUT" "both are counted"
else
  test_skip "jq is not installed"
fi

# stress TIMES [PATH]: stress_test.sh in a copy of its folders, where the
# functions write down each call.
stress() {
  : >"$WORK/calls"
  OUT="$(env -i "${TRACE_ENV[@]}" PATH="${2:-$PATH}" CALLS="$WORK/calls" "$BASH" "$WORK/repo/benches/stress_test.sh" "$1" 2>&1)"
}
functions="$WORK/repo/defaults/.chezmoitemplates/functions"
mkdir -p "$WORK/repo/benches" "$functions/security" "$functions/files" "$WORK/bin"
trace_copy "$REPO_ROOT/benches/stress_test.sh" "$WORK/repo/benches"
# shellcheck disable=SC2016 # for the function
printf '%s() { echo "$FUNCNAME $*" >>"$CALLS"; return 1; }\n' genpass >"$functions/security/genpass.sh"

test_start "stress_test_calls_each_function"
stress 3
assert_equals $'genpass 16\ngenpass 16\ngenpass 16' "$(cat "$WORK/calls")" "as often as asked; a failure does not stop it"
assert_contains "Stress testing genpass (3 iterations)..." "$OUT" "it says what it does"
assert_contains "Per call: " "$OUT" "and how long a call took"
assert_not_contains "extract" "$OUT" "a function that is not there is left out"
sed 's/genpass/extract/' "$functions/security/genpass.sh" >"$functions/files/extract.sh"
for tool in dirname date; do ln -s "$(type -P "$tool")" "$WORK/bin/$tool"; done
stress 2 "$WORK/bin"
assert_equals "genpass 16
genpass 16
extract --help
extract --help" "$(cat "$WORK/calls")" "without perl too"
stress 1
assert_file_exists "$REPO_ROOT/defaults/.chezmoitemplates/functions/security/genpass.sh" "the function it reads is where it looks"
assert_file_exists "$REPO_ROOT/defaults/.chezmoitemplates/functions/files/extract.sh" "and so is the other"

print_summary
