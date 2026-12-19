#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# tools/ci/dot-cli-startup-bench.sh
#
# Sub-100ms cold-start gate for the `dot` CLI dispatcher.
#
# The §3 audit roadmap calls for measuring `dot help` / `dot version`
# cold-start time and gating PRs on a regression budget. This script
# runs the dispatcher WARMUP times untimed, then N timed times under a
# clean shell, and exits non-zero when the fastest timed run exceeds
# the budget. The median is printed for reference only.
#
# Why the fastest run: a slower dispatcher is slower on every run, so
# the minimum still catches a regression, while noise on a shared
# runner only ever adds time. Hosted macOS runners put the median of
# `dot --version` at 41-58ms against a 40ms budget while their fastest
# run was 17-22ms (5 of 30 runs red, December 2026). The warm-up runs
# keep a cold disk cache out of the timed runs.
#
# Usage:
#   bash tools/ci/dot-cli-startup-bench.sh [--budget-ms <n>] [--runs <n>] [--warmup <n>] [--cmd <argv>]
#
# Env overrides:
#   DOT_BENCH_BUDGET_MS   Default budget in ms (default: 250).
#   DOT_BENCH_RUNS        Number of timed runs (default: 11; best-of-N).
#   DOT_BENCH_WARMUP      Untimed runs first (default: 2).
#   DOT_BENCH_CMD         Argv passed to `dot` (default: "version").
#
# The default budget is 250ms — looser than the §3 aspirational 100ms
# while we lazy-load mise/asdf/etc. CI ratchets this number down as
# improvements land. Bench *failure* is a hard build failure.

set -euo pipefail

BUDGET_MS="${DOT_BENCH_BUDGET_MS:-250}"
RUNS="${DOT_BENCH_RUNS:-11}"
WARMUP="${DOT_BENCH_WARMUP:-2}"
DOT_ARGV_RAW="${DOT_BENCH_CMD:-version}"

# _parse_args "$@": set BUDGET_MS, RUNS and DOT_ARGV_RAW from the flags.
_parse_args() {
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
      --warmup)
        WARMUP="$2"
        shift 2
        ;;
      --cmd)
        DOT_ARGV_RAW="$2"
        shift 2
        ;;
      -h | --help)
        sed -n '5,33p' "${BASH_SOURCE[0]}"
        exit 0
        ;;
      *)
        echo "Unknown arg: $1" >&2
        exit 2
        ;;
    esac
  done
}
_parse_args "$@"

# Locate the dot dispatcher binary. Prefer the repo-local copy so a
# user-installed `dot` on PATH can't sneak in.
_locate_dot() {
  REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
  DOT_BIN="$REPO_ROOT/bin/dot"
  if [[ ! -x "$DOT_BIN" ]] && command -v dot >/dev/null 2>&1; then
    DOT_BIN="$(command -v dot)"
  fi
  if [[ ! -f "$DOT_BIN" ]]; then
    echo "::error::dot binary not found at $DOT_BIN" >&2
    exit 2
  fi
}
_locate_dot

# Portable wall-clock to ms. macOS bash 3.2 has no $EPOCHREALTIME.
_now_ms() {
  if [[ -n "${EPOCHREALTIME:-}" ]]; then
    # zsh / bash 5+: floating-point seconds.
    awk -v t="$EPOCHREALTIME" 'BEGIN{printf "%d\n", t*1000}'
  elif grep -qE '^[0-9]+$' < <(date +%s%N 2>/dev/null); then
    # GNU date: nanoseconds.
    echo $(($(date +%s%N) / 1000000))
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import time; print(int(time.time()*1000))'
  else
    # Fall back to seconds × 1000 (low resolution; warn).
    echo "::warning::no high-resolution clock; using whole-second precision" >&2
    echo $(($(date +%s) * 1000))
  fi
}

# Parse argv string (space-separated).
read -r -a DOT_ARGV <<<"$DOT_ARGV_RAW"

echo "dot CLI cold-start benchmark"
echo "  binary : $DOT_BIN"
echo "  argv   : ${DOT_ARGV[*]}"
echo "  warmup : $WARMUP"
echo "  runs   : $RUNS"
echo "  budget : ${BUDGET_MS}ms"
echo

# _run_dot LABEL: run the dispatcher once; exit 1 when it fails.
# `env -i` strips inherited cached state so we measure cold-start, not
# warm-cache. Keep PATH so the dispatcher can find git/awk/etc.
# A run that fails is a failed gate: a crash is fast, not a pass.
_run_dot() {
  local rc=0
  env -i HOME="$HOME" PATH="$PATH" "$DOT_BIN" "${DOT_ARGV[@]}" >/dev/null 2>&1 || rc=$?
  if ((rc != 0)); then
    echo "::error::$1: dot ${DOT_ARGV[*]} exited $rc" >&2
    exit 1
  fi
}

# _sample: WARMUP untimed runs, then RUNS timed ones into samples[].
_sample() {
  local i start_ms end_ms elapsed
  for ((i = 1; i <= WARMUP; i++)); do
    _run_dot "warm-up $i"
  done
  for ((i = 1; i <= RUNS; i++)); do
    start_ms="$(_now_ms)"
    _run_dot "run $i"
    end_ms="$(_now_ms)"
    elapsed=$((end_ms - start_ms))
    samples+=("$elapsed")
    printf '  run %2d: %dms\n' "$i" "$elapsed"
  done
}
samples=()
_sample

# Fastest timed run (gated) and median (odd RUNS → middle value; reported).
best="$(printf '%s\n' "${samples[@]}" | sort -n | head -1)"
median="$(printf '%s\n' "${samples[@]}" | sort -n | awk -v n="$RUNS" 'NR==int(n/2)+1{print; exit}')"
echo
echo "best: ${best}ms  median: ${median}ms  budget: ${BUDGET_MS}ms"

# Optional baseline record for trend tracking.
baseline_file="${DOT_BENCH_BASELINE:-${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/dot-cli-startup-baseline.txt}"
mkdir -p "$(dirname "$baseline_file")" 2>/dev/null || true
printf '%s\n' "$best" >"$baseline_file"

_gate() {
  if ((best > BUDGET_MS)); then
    echo "::error::dot CLI cold-start regression: fastest of $RUNS runs ${best}ms > budget ${BUDGET_MS}ms" >&2
    echo "  Possible causes: a slow source-time helper in bin/dot," >&2
    echo "  an unconditional ${BUDGET_MS}ms+ tool init at top of a sourced lib, or" >&2
    echo "  unnecessary jq/awk calls before the dispatcher case statement." >&2
    exit 1
  fi

  echo "✓ dot CLI cold-start within budget"
}
_gate
