#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tools/ci/hook-bench.sh: the agent hook's p95 gate. It runs, through a link
# and by its path from there, in a tree whose bin/dot is a stub that writes the session's state file and
# takes STUB_MS to do it, so a pass, a fail and the guard against timing a
# hook that wrote nothing are each chosen by the fixture.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/hook-bench-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
T="$WORK/tree"
mkdir -p "$T/tools/ci" "$T/bin"
ln -s "$REPO_ROOT/tools/ci/hook-bench.sh" "$T/tools/ci/"
# The stub: like the hook, it records the session named on stdin.
cat >"$T/bin/dot" <<'EOF'
session="$(sed -n 's/.*"session_id":"\([^"]*\)".*/\1/p')"
[[ "${STUB_WRITES:-1}" == 1 ]] || exit 0
mkdir -p "$XDG_STATE_HOME/dot/cli/agents/claude"
echo '{}' >"$XDG_STATE_HOME/dot/cli/agents/claude/$session.json"
# STUB_BUSY N: slow for the first N events only, as on a busy runner.
echo >>"$XDG_STATE_HOME/calls"
[[ "$(wc -l <"$XDG_STATE_HOME/calls")" -gt "${STUB_BUSY:-1000000}" ]] ||
  [[ "${STUB_MS:-0}" == 0 ]] || sleep "0.$(printf '%03d' "$STUB_MS")"
EOF

# The bench needs bash 5. The suite may run under macOS /bin/bash 3.2, so
# take the first bash on PATH when this one is older; with none, skip.
BASH5="$BASH"
if ((BASH_VERSINFO[0] < 5)); then
  BASH5="$(command -v bash || true)"
  [[ -n "$BASH5" ]] && "$BASH5" -c '[[ -n "${EPOCHREALTIME:-}" ]]' 2>/dev/null || BASH5=""
fi
if [[ -z "$BASH5" ]]; then
  echo "  (no bash 5 on PATH: hook-bench cases skipped)"
  print_summary
  exit 0
fi

# bench [VAR=value...] -- ARGS...: the bench under bash 5; sets RC and OUT.
bench() {
  local -a vars=()
  while [[ $# -gt 0 && "$1" != -- ]]; do
    vars+=("$1")
    shift
  done
  shift
  RC=0
  OUT="$(cd "$T" && env ${vars[@]+"${vars[@]}"} "$BASH5" tools/ci/hook-bench.sh "$@" 2>&1)" || RC=$?
}

test_start "a_fast_hook_passes"
bench -- --runs 5 --budget-ms 10000
assert_equals "0" "$RC" "within budget exits 0"
assert_contains "agent hook: 5 events" "$OUT" "it reports how many events it timed"
assert_contains "✓ agent hook within budget" "$OUT" "and says it passed"

test_start "the_runs_and_budget_come_from_the_environment_too"
bench DOT_HOOK_BENCH_RUNS=3 DOT_HOOK_BENCH_BUDGET_MS=10000 --
assert_equals "0|yes" "$RC|$([[ "$OUT" == *"agent hook: 3 events"* ]] && echo yes)" "no arguments: the env sets both"

test_start "a_single_run_is_its_own_median"
bench -- --runs 1 --budget-ms 10000
assert_equals "0" "$RC" "one event exits 0"
assert_true "[[ '$OUT' =~ p50\ [0-9]+ms\ +p95\ [0-9]+ms ]]" "and still yields a p50 and a p95"

test_start "a_slow_hook_fails_the_gate"
bench STUB_MS=60 -- --runs 3 --budget-ms 20
assert_equals "1" "$RC" "over budget exits 1"
assert_contains "::error::agent hook p95" "$OUT" "with a CI error naming the p95"
assert_contains "> budget 20ms" "$OUT" "and the budget"

assert_equals "3" "$(grep -c 'agent hook: 3 events' <<<"$OUT")" "after three slow rounds"

test_start "one_slow_round_on_a_busy_runner_is_not_a_slow_hook"
bench STUB_MS=900 STUB_BUSY=4 -- --runs 3 --budget-ms 800
assert_equals "0" "$RC" "a later round is within budget"
rounds="$(grep -c 'agent hook: 3 events' <<<"$OUT")"
# The third when the machine that runs this test is busy in the second too.
assert_true "[[ '$rounds' == [23] ]]" "and the slow one is reported ($rounds rounds)"

test_start "a_hook_that_writes_nothing_is_not_timed_as_a_pass"
bench STUB_WRITES=0 -- --runs 2 --budget-ms 10000
assert_equals "1" "$RC" "no state file fails the gate"
assert_contains "wrote no state file" "$OUT" "and says why"

test_start "bad_usage_and_old_bash_exit_2"
bench -- --bogus
assert_equals "2" "$RC" "an unknown argument"
RC=0
OUT="$(cd "$T" && "$BASH5" -c 'unset EPOCHREALTIME; . "$0" --runs 1' tools/ci/hook-bench.sh 2>&1)" || RC=$?
assert_equals "2" "$RC" "a bash without EPOCHREALTIME"
assert_contains "needs bash 5" "$OUT" "is named"

test_start "help_says_what_it_measures"
bench -- --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "p95 gate for the agent hook" "$OUT" "with the purpose"
assert_contains "--budget-ms" "$OUT" "and the options"

print_summary
