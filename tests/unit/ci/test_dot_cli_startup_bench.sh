#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Tests for tools/ci/dot-cli-startup-bench.sh — sub-100ms CLI
# cold-start gate. Covers existence, syntax, help, and a relaxed
# bench run against a comfortable budget.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

SCRIPT_FILE="$REPO_ROOT/tools/ci/dot-cli-startup-bench.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "script_exists"
assert_file_exists "$SCRIPT_FILE" "tools/ci/dot-cli-startup-bench.sh must exist"

test_start "script_valid_syntax"
if bash -n "$SCRIPT_FILE" 2>/dev/null; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST"
fi

test_start "script_help"
if bash "$SCRIPT_FILE" --help 2>&1 | grep -q 'cold-start'; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST"
fi

# Run a small bench with a deliberately loose budget so the test
# remains stable across diverse CI runners. We only verify the
# pipeline runs end-to-end and prints a median; the per-OS gate
# budgets live in `.github/workflows/dot-cli-bench.yml`.
test_start "script_executes_5_runs"
out="$(DOT_BENCH_BASELINE="$XDG_CACHE_HOME/dotfiles/startup-baseline.txt" \
  bash "$SCRIPT_FILE" --runs 5 --budget-ms 500 2>&1 || true)"
if [[ "$out" == *"median:"* ]] && [[ "$out" == *"within budget"* ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST"
  printf '    last 5 lines:\n%s\n' "$(printf '%s' "$out" | tail -5)"
fi

test_start "baseline_isolated_from_checkout"
assert_file_exists "$XDG_CACHE_HOME/dotfiles/startup-baseline.txt" "benchmark baseline must use an isolated writable cache"

# Bench should refuse unknown flags (defensive).
test_start "script_rejects_unknown_flag"
if bash "$SCRIPT_FILE" --definitely-not-a-real-flag 2>/dev/null; then
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: should have rejected"
else
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
fi

# A command that fails fast must fail the gate, not pass it as "fast":
# each run's exit status used to be discarded with `|| true`.
test_start "failing_command_fails_the_gate"
rc=0
out="$(DOT_BENCH_BASELINE="$XDG_CACHE_HOME/dotfiles/startup-baseline-fail.txt" \
  bash "$SCRIPT_FILE" --runs 3 --budget-ms 100000 --cmd no-such-verb-zz 2>&1)" || rc=$?
assert_not_equals "0" "$rc" "a crashing dot command exits non-zero"
assert_contains "exited" "$out" "and the log names the failing run"

# The checkout's bin/dot wins over a `dot` on PATH; PATH's is the fallback
# only when the checkout's is not executable. A fixture tree holds a link to
# the bench, run by its path from there so that coverage counts it, and a
# stub bin/dot; another stub `dot` sits on PATH.
test_start "prefers_the_checkout_dot_over_path"
fx="$XDG_CACHE_HOME/bench-fx"
mkdir -p "$fx/tools/ci" "$fx/bin" "$fx/path"
ln -s "$SCRIPT_FILE" "$fx/tools/ci/dot-cli-startup-bench.sh"
printf '#!/bin/sh\nexit 0\n' | tee "$fx/bin/dot" >"$fx/path/dot"
chmod +x "$fx/bin/dot" "$fx/path/dot"
bench_binary() {
  (cd "$fx" && DOT_BENCH_BASELINE="$fx/baseline.txt" PATH="$fx/path:$PATH" \
    bash tools/ci/dot-cli-startup-bench.sh --runs 1 --budget-ms 100000 2>&1) |
    sed -n 's/^  binary : //p'
}
assert_equals "$fx/bin/dot" "$(bench_binary)" "an executable checkout dot is used"
chmod -x "$fx/bin/dot"
assert_equals "$fx/path/dot" "$(bench_binary)" "a non-executable one falls back to PATH"

# A stub dot that is slow (1.5 s) for its first SLOW calls, then takes 20 ms:
# it stands in for a cold disk cache, and for one noisy-runner stall. The time
# is a file of milliseconds that the stub moves on and a stub `date` reads, so
# the figures are exact and nothing sleeps. $EPOCHREALTIME is unset, as in an
# older bash, for the bench to ask `date`.
slow_fx="$XDG_CACHE_HOME/bench-slow"
mkdir -p "$slow_fx/tools/ci" "$slow_fx/bin" "$slow_fx/path"
ln -s "$SCRIPT_FILE" "$slow_fx/tools/ci/dot-cli-startup-bench.sh"
cat >"$slow_fx/bin/dot" <<STUB
#!/bin/sh
n=\$(cat "$slow_fx/count" 2>/dev/null || echo 0)
n=\$((n + 1))
echo "\$n" >"$slow_fx/count"
took=20
[ "\$n" -le "\$(cat "$slow_fx/slow")" ] && took=1500
echo \$((\$(cat "$slow_fx/now") + took)) >"$slow_fx/now.new"
mv "$slow_fx/now.new" "$slow_fx/now"
STUB
printf '#!/bin/sh\necho "$(cat "%s")000000"\n' "$slow_fx/now" >"$slow_fx/path/date"
chmod +x "$slow_fx/bin/dot" "$slow_fx/path/date"
# slow_bench SLOW ARGS...: reset the stub's call count and run the bench.
slow_bench() {
  echo "$1" >"$slow_fx/slow"
  echo 1700000000000 >"$slow_fx/now"
  rm -f "$slow_fx/count"
  shift
  (cd "$slow_fx" && DOT_BENCH_BASELINE="$slow_fx/baseline.txt" PATH="$slow_fx/path:$PATH" \
    bash -c 'unset EPOCHREALTIME; . tools/ci/dot-cli-startup-bench.sh' _ "$@" 2>&1)
}

# Two cold calls land in the default warm-up; the one timed run is fast.
test_start "the_warm_up_runs_absorb_a_cold_start"
rc=0
out="$(slow_bench 2 --runs 1 --budget-ms 1000)" || rc=$?
assert_equals "0" "$rc" "the cold calls are not timed"
assert_contains "warmup : 2" "$out" "two warm-up runs by default"
assert_equals "3" "$(cat "$slow_fx/count")" "two warm-ups, then one timed run"

# Three slow timed runs and one fast: the fastest decides, the median
# (slow) would have failed the gate.
test_start "the_fastest_timed_run_counts"
rc=0
out="$(slow_bench 3 --warmup 0 --runs 4 --budget-ms 1000)" || rc=$?
assert_equals "0" "$rc" "one fast run passes the gate"
assert_contains "best: 20ms  median: 1500ms  budget: 1000ms" "$out" "the fastest run is reported with the median"
assert_equals "20" "$(cat "$slow_fx/baseline.txt")" "and recorded as the baseline"

# Every run slow is a real regression and still fails.
test_start "every_run_slow_fails_the_gate"
rc=0
out="$(slow_bench 9 --warmup 0 --runs 3 --budget-ms 1000)" || rc=$?
assert_not_equals "0" "$rc" "a uniformly slow dot fails"
assert_contains "fastest of 3 runs 1500ms > budget 1000ms" "$out" "and the error names the fastest run"

test_start "no_dot_at_all_is_a_usage_error"
rm "$fx/bin/dot"
rc=0
out="$(cd "$fx" && PATH="$(path_without "$fx/nodot" dot)" bash tools/ci/dot-cli-startup-bench.sh 2>&1)" || rc=$?
assert_equals "2" "$rc" "nothing to time exits 2"
assert_contains "::error::dot binary not found at $fx/bin/dot" "$out" "and names the path"

# The clock a machine has: bash 5 has its own; an older bash (its variable
# unset here) uses GNU date's nanoseconds, then python3, then whole seconds.
# A stub date with no %N stands for BSD's.
printf '#!/bin/sh\nexit 0\n' >"$fx/bin/dot"
mkdir -p "$fx/bsd"
printf '#!/bin/sh\n[ "$1" = "+%%s" ] && echo 1700000000 || echo 1700000000N\n' >"$fx/bsd/date"
printf '#!/bin/sh\necho 1700000000123456789\n' >"$fx/path/date"
chmod +x "$fx/bin/dot" "$fx/bsd/date" "$fx/path/date"
# old_bash_bench PATH: one timed run without $EPOCHREALTIME; sets rc and out.
old_bash_bench() {
  rc=0
  out="$(cd "$fx" && DOT_BENCH_BASELINE="$fx/baseline.txt" PATH="$1" bash -c \
    'unset EPOCHREALTIME; . tools/ci/dot-cli-startup-bench.sh' _ --runs 1 --warmup 0 --budget-ms 100000 2>&1)" || rc=$?
}

test_start "an_older_bash_still_times_the_runs"
old_bash_bench "$fx/path:$PATH"
assert_equals "0" "$rc" "GNU date times the run"
assert_contains "run  1: 0ms" "$out" "from its nanoseconds"
printf '#!/bin/sh\necho 5000\n' >"$fx/bsd/python3"
chmod +x "$fx/bsd/python3"
old_bash_bench "$fx/bsd:$PATH"
assert_equals "0" "$rc" "python3 does where date has none"
assert_not_contains "::warning::" "$out" "to the millisecond"
rm "$fx/bsd/python3"
old_bash_bench "$fx/bsd:$(path_without "$fx/nopy" python3 date)"
assert_equals "0" "$rc" "whole seconds are the last resort"
assert_contains "::warning::no high-resolution clock; using whole-second precision" "$out" "and the log says so"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
