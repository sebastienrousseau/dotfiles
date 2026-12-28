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
# only when the checkout's is not executable. A fixture tree holds a copy of
# the bench and a stub bin/dot; another stub `dot` sits on PATH.
test_start "prefers_the_checkout_dot_over_path"
fx="$XDG_CACHE_HOME/bench-fx"
mkdir -p "$fx/tools/ci" "$fx/bin" "$fx/path"
cp "$SCRIPT_FILE" "$fx/tools/ci/dot-cli-startup-bench.sh"
printf '#!/bin/sh\nexit 0\n' | tee "$fx/bin/dot" >"$fx/path/dot"
chmod +x "$fx/bin/dot" "$fx/path/dot"
bench_binary() {
  DOT_BENCH_BASELINE="$fx/baseline.txt" PATH="$fx/path:$PATH" \
    bash "$fx/tools/ci/dot-cli-startup-bench.sh" --runs 1 --budget-ms 100000 2>&1 |
    sed -n 's/^  binary : //p'
}
assert_equals "$fx/bin/dot" "$(bench_binary)" "an executable checkout dot is used"
chmod -x "$fx/bin/dot"
assert_equals "$fx/path/dot" "$(bench_binary)" "a non-executable one falls back to PATH"

# A stub dot that is slow (1.5 s) for its first SLOW calls, then fast: it
# stands in for a cold disk cache, and for one noisy-runner stall. The gap to
# the 1 s budget is wide, because a busy macOS runner took over 0.3 s for a
# stub that does nothing.
slow_fx="$XDG_CACHE_HOME/bench-slow"
mkdir -p "$slow_fx/tools/ci" "$slow_fx/bin"
cp "$SCRIPT_FILE" "$slow_fx/tools/ci/dot-cli-startup-bench.sh"
cat >"$slow_fx/bin/dot" <<STUB
#!/bin/sh
n=\$(cat "$slow_fx/count" 2>/dev/null || echo 0)
n=\$((n + 1))
echo "\$n" >"$slow_fx/count"
[ "\$n" -le "\$(cat "$slow_fx/slow")" ] && sleep 1.5
exit 0
STUB
chmod +x "$slow_fx/bin/dot"
# slow_bench SLOW ARGS...: reset the stub's call count and run the bench.
slow_bench() {
  echo "$1" >"$slow_fx/slow"
  rm -f "$slow_fx/count"
  shift
  DOT_BENCH_BASELINE="$slow_fx/baseline.txt" bash "$slow_fx/tools/ci/dot-cli-startup-bench.sh" "$@" 2>&1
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
assert_contains "best: " "$out" "the fastest run is reported"

# Every run slow is a real regression and still fails.
test_start "every_run_slow_fails_the_gate"
rc=0
out="$(slow_bench 9 --warmup 0 --runs 3 --budget-ms 1000)" || rc=$?
assert_not_equals "0" "$rc" "a uniformly slow dot fails"
assert_contains "fastest of 3 runs" "$out" "and the error names the fastest run"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
