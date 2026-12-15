#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Zero-dependency native zsh startup latency SLO benchmark (P1.46 / WP-SP1).
# Measures N interactive zsh startups, prints median and p95 in ms, and fails
# if median exceeds --budget-ms (default: 0 = report only).
set -euo pipefail

RUNS=10
BUDGET_MS=0
JSON_OUT=0
SHELL_CMD="zsh -i -c exit"

usage() {
  printf 'Usage: %s [--runs N] [--budget-ms MS] [--cmd "zsh -i -c exit"] [--json]\n' "$(basename "$0")"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --runs)
      RUNS="${2:-10}"
      shift 2
      ;;
    --budget-ms)
      BUDGET_MS="${2:-0}"
      shift 2
      ;;
    --cmd)
      SHELL_CMD="${2:-zsh -i -c exit}"
      shift 2
      ;;
    --json)
      JSON_OUT=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'bench-zsh-slo: unknown option: %s\n' "$1" >&2
      exit 2
      ;;
  esac
done

python3 - "$RUNS" "$BUDGET_MS" "$JSON_OUT" "$SHELL_CMD" <<'PY'
import json, shlex, statistics, subprocess, sys, time

runs = int(sys.argv[1])
budget_ms = float(sys.argv[2])
json_out = sys.argv[3] == "1"
cmd = shlex.split(sys.argv[4])

samples = []
for _ in range(runs):
    t0 = time.perf_counter_ns()
    res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
    dt_ms = (time.perf_counter_ns() - t0) / 1_000_000.0
    if res.returncode != 0:
        print(f"bench-zsh-slo: command exited {res.returncode}: {cmd}", file=sys.stderr)
        sys.exit(1)
    samples.append(dt_ms)

samples.sort()
median_ms = statistics.median(samples)
p95_idx = min(len(samples) - 1, max(0, int(len(samples) * 0.95)))
p95_ms = samples[p95_idx]
passed = budget_ms <= 0 or median_ms <= budget_ms

if json_out:
    print(json.dumps({"runs": runs, "median_ms": round(median_ms, 2), "p95_ms": round(p95_ms, 2), "budget_ms": budget_ms, "pass": passed}))
else:
    print(f"bench-zsh-slo: runs={runs} median={median_ms:.2f}ms p95={p95_ms:.2f}ms budget={budget_ms:.0f}ms status={'PASS' if passed else 'FAIL'}")

sys.exit(0 if passed else 1)
PY
