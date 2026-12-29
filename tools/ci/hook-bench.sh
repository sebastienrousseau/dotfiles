#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# tools/ci/hook-bench.sh: p95 gate for the agent hook.
#
# Claude Code, Gemini CLI and Codex run `dot cli hook run` on every prompt,
# tool call and stop, so its cost multiplies by every tool call of every
# agent. This runs N events through bin/dot exactly as an agent's hook does
# (payload on stdin, a sandboxed state dir), and exits 1 when the 95th
# percentile is over the budget in each of three rounds: a slower hook is
# slow in all of them, a busy CI runner (p95 69 ms, p50 7 ms) seldom is.
#
# Usage:
#   bash tools/ci/hook-bench.sh [--budget-ms <n>] [--runs <n>]
#
# Env overrides:
#   DOT_HOOK_BENCH_BUDGET_MS  p95 budget in ms (default: 30).
#   DOT_HOOK_BENCH_RUNS       Events to time (default: 100).
#
# Needs bash 5 ($EPOCHREALTIME); the hook itself runs under the first bash on
# PATH, as an agent would start it.

set -euo pipefail

BUDGET_MS="${DOT_HOOK_BENCH_BUDGET_MS:-30}"
RUNS="${DOT_HOOK_BENCH_RUNS:-100}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# parse_args ARGS...: set BUDGET_MS and RUNS; bad usage exits 2.
parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --budget-ms)
        BUDGET_MS="$2"
        shift 2
        ;;
      --runs)
        RUNS="$2"
        shift 2
        ;;
      -h | --help)
        sed -n '5,22p' "${BASH_SOURCE[0]}"
        exit 0
        ;;
      *)
        echo "Unknown arg: $1" >&2
        exit 2
        ;;
    esac
  done
}

# _us: the wall clock in microseconds.
_us() { local t="${EPOCHREALTIME/[.,]/}" && printf '%s' "$((10#$t))"; }

# hook_event STATE_DIR I: event I through bin/dot, as an agent's hook runs it.
hook_event() {
  local events=(UserPromptSubmit PreToolUse PostToolUse Notification Stop)
  printf '{"session_id":"bench-%d","hook_event_name":"%s","cwd":"%s","tool_name":"Bash"}' \
    "$(($2 % 4))" "${events[$2 % 5]}" "$REPO_ROOT" |
    XDG_STATE_HOME="$1" bash "$REPO_ROOT/bin/dot" cli hook run --agent claude
}

# time_events STATE_DIR: one untimed run (the first exec pays for loading
# bash and jq from disk), then RUNS timed ones; prints each in ms.
time_events() {
  local i start end
  hook_event "$1" 0
  for ((i = 0; i < RUNS; i++)); do
    start="$(_us)"
    hook_event "$1" "$i"
    end="$(_us)"
    echo "$(((end - start) / 1000))"
  done
}

# round STATE_DIR SAMPLES: report p50 and p95; return 1 over the budget, and
# exit when the hook wrote nothing (the timings would measure nothing).
round() {
  local sorted p50 p95
  sorted="$(sort -n <<<"$2")"
  p50="$(sed -n "$(((RUNS + 1) / 2))p" <<<"$sorted")"
  p95="$(sed -n "$(((RUNS * 95 + 99) / 100))p" <<<"$sorted")"
  echo "agent hook: $RUNS events  p50 ${p50}ms  p95 ${p95}ms  budget ${BUDGET_MS}ms"
  [[ -s "$1/dot/cli/agents/claude/bench-0.json" ]] || {
    echo "::error::the hook wrote no state file; the timings measure nothing" >&2
    exit 1
  }
  ((p95 <= BUDGET_MS))
}

# gate STATE_DIR: pass on the first round within the budget, of three.
gate() {
  local i
  for i in 1 2 3; do
    if round "$1" "$(time_events "$1")"; then
      echo "✓ agent hook within budget"
      return 0
    fi
  done
  echo "::error::agent hook p95 > budget ${BUDGET_MS}ms, in each of $i rounds" >&2
  echo "  Every agent tool call pays this twice (PreToolUse, PostToolUse)." >&2
  echo "  Look for a fork added to plugins/cli/libexec/hook.sh or to the" >&2
  echo "  fast path at the top of bin/dot." >&2
  exit 1
}

main() {
  parse_args "$@"
  if [[ -z "${EPOCHREALTIME:-}" ]]; then
    echo "::error::hook-bench needs bash 5 (\$EPOCHREALTIME); this is $BASH_VERSION" >&2
    exit 2
  fi
  # Global: the EXIT trap runs after main has returned.
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/hook-bench.XXXXXX")"
  trap 'rm -rf "$WORK"' EXIT
  gate "$WORK"
}

main "$@"
