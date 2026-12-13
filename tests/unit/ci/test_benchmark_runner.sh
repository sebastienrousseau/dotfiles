#!/usr/bin/env bash
# Copyright (c) 2015-2026 Dotfiles. All rights reserved.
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

print_summary
