#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Unit tests for benches/benchmark_runner.sh (zero-match failure and happy path).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

RUNNER="$REPO_ROOT/benches/benchmark_runner.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Extract function definitions from benches/benchmark_runner.sh without running main.
FUNCS="$WORK/funcs.sh"
awk '/^main\(\)/ { exit } { print }' "$RUNNER" >"$FUNCS"

test_start "benchmark_function_sourcing_fails_when_zero_functions"
empty_root="$WORK/empty"
mkdir -p "$empty_root/defaults/.chezmoitemplates/functions"
rc=0
out="$(
  bash -c "
    source '$FUNCS'
    REPO_ROOT='$empty_root'
    benchmark_function_sourcing
  " 2>&1
)" || rc=$?
assert_equals 1 "$rc" "zero function files exits 1"
assert_contains "No function files found" "$out" "reports missing function files"

test_start "benchmark_function_sourcing_counts_real_functions"
full_root="$WORK/full"
mkdir -p "$full_root/defaults/.chezmoitemplates/functions"
printf 'dummy_fn() { :; }\n' >"$full_root/defaults/.chezmoitemplates/functions/a.sh"
printf 'dummy_fn2() { :; }\n' >"$full_root/defaults/.chezmoitemplates/functions/b.sh"
out="$(
  bash -c "
    source '$FUNCS'
    REPO_ROOT='$full_root'
    benchmark_function_sourcing
  " 2>&1
)"
assert_equals 0 $? "real function files pass"
assert_contains "All 2 functions load" "$out" "reports exact function count 2"

test_start "benchmark_memory_usage_fails_when_zero_functions"
rc=0
out="$(
  bash -c "
    ps() { echo 1024; }
    source '$FUNCS'
    REPO_ROOT='$empty_root'
    benchmark_memory_usage
  " 2>&1
)" || rc=$?
assert_equals 1 "$rc" "memory benchmark with zero functions exits 1"
assert_contains "no function files loaded" "$out" "reports zero functions loaded"

test_start "benchmark_memory_usage_runs_with_real_functions"
out="$(
  bash -c "
    ps() { echo 1024; }
    source '$FUNCS'
    store_result() { :; }
    REPO_ROOT='$full_root'
    benchmark_memory_usage
  " 2>&1
)"
assert_equals 0 $? "memory benchmark succeeds with real functions"
assert_contains "Memory usage" "$out" "prints memory usage result"

# A stub shell: its first start takes FIRST seconds, as one that builds its
# caches does, and later ones REST.
bench_shell() {
  rm -rf "$WORK/shell"
  mkdir -p "$WORK/shell"
  printf '#!/bin/sh\n[ -e "%s" ] && exec sleep %s\n: >"%s"\nexec sleep %s\n' \
    "$WORK/shell/started" "$2" "$WORK/shell/started" "$1" >"$WORK/shell/stubsh"
  chmod +x "$WORK/shell/stubsh"
  PATH="$WORK/shell:$PATH" bash -c "
    source '$FUNCS'
    store_result() { :; }
    benchmark_single_shell stubsh stubsh 300
    echo \"failures=\$BENCH_FAILURES\"
  " 2>&1
}

test_start "benchmark_leaves_out_the_first_start"
rc=0
out="$(bench_shell 3 0)" || rc=$?
assert_equals 0 "$rc" "the benchmark runs"
assert_contains "PASS" "$out" "a shell that is only slow the first time passes"

test_start "benchmark_fails_a_slow_shell_and_carries_on"
rc=0
out="$(bench_shell 0.5 0.5)" || rc=$?
assert_equals 0 "$rc" "a failure does not stop the remaining benchmarks"
assert_contains "exceeds 300ms" "$out" "a shell that is always slow fails"
assert_contains "failures=1" "$out" "and is counted"

# ps reports 1 MB before the functions load and 100 MB after.
test_start "benchmark_counts_too_much_memory"
out="$(
  bash -c "
    ps() { if [[ -e '$WORK/measured' ]]; then echo 102400; else : >'$WORK/measured'; echo 1024; fi; }
    source '$FUNCS'
    store_result() { :; }
    REPO_ROOT='$full_root'
    benchmark_memory_usage
    echo \"failures=\$BENCH_FAILURES\"
  " 2>&1
)"
assert_contains "exceeds 50MB" "$out" "99 MB of functions fails"
assert_contains "failures=1" "$out" "and is counted"

test_start "benchmark_counts_a_regression"
printf '{"metric": "zsh_startup", "value": 100}\n' >"$WORK/baseline.json"
printf '{"metric": "zsh_startup", "value": 150}\n' >"$WORK/results.json"
out="$(
  bash -c "
    source '$FUNCS'
    BASELINE_FILE='$WORK/baseline.json'
    RESULTS_FILE='$WORK/results.json'
    check_regression
    echo \"failures=\$BENCH_FAILURES\"
  " 2>&1
)"
assert_contains "increased 50%" "$out" "a start 50% slower than the baseline is a regression"
assert_contains "failures=1" "$out" "and is counted"

print_summary
