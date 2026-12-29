#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Same-runner interleaved A/B performance gate with bootstrap 95% CI (P1.47 / F54 / F70).

Eliminates cross-runner wall-clock variance by running base and head commands
interleaved (A, B, A, B, ...) on the same VM and requiring BOTH a practical
effect size (ratio > max_ratio and delta > min_delta_ms) AND non-overlapping
95% bootstrap confidence intervals before failing.

Subcommands:
  run      Measure base-cmd vs head-cmd interleaved N times and gate.
  compare  Compare two JSON sample files ({"samples_ms": [...]}) and gate.
  measure  Time one command N times; print its median and 95% CI, and gate it.
  runner   Print how many times slower than the reference this machine is.

A target in milliseconds means the reference machine's. As in
benches/test_perf_budgets.sh, measure multiplies it by the runner factor: the
cost of starting a bash here over its cost there, never below 1, and past 4 the
machine is too slow to judge.
"""

from __future__ import annotations

import argparse
import json
import os
import random
import shlex
import statistics
import subprocess
import sys
import time
from pathlib import Path

SPAWN = ["bash", "--noprofile", "--norc", "-c", "x=$(printf ok)"]
REFERENCE_MS = int(os.environ.get("PERF_CALIBRATION_REF_US", "5800")) / 1000
CAP = 4.0


def spawn_once() -> float:
    """Milliseconds to start a bash that runs one command substitution."""
    return time_argv(SPAWN)


def runner_factor(spawns: list[float]) -> float:
    """How many times slower than the reference machine, never below 1."""
    return round(max(1.0, statistics.median(spawns) / REFERENCE_MS), 2)


def bootstrap_ci(samples: list[float], resamples: int = 1000, seed: int = 42) -> tuple[float, float]:
    """Return (low, high) 95% bootstrap confidence interval of the median."""
    if not samples:
        return (0.0, 0.0)
    rng = random.Random(seed)
    n = len(samples)
    medians = sorted(
        statistics.median(samples[rng.randrange(n)] for _ in range(n))
        for _ in range(resamples)
    )
    return (medians[int(0.025 * resamples)], medians[int(0.975 * resamples)])


def time_argv(argv: list[str]) -> float:
    """Run argv and return elapsed milliseconds; raise on non-zero exit."""
    t0 = time.perf_counter()
    proc = subprocess.run(argv, capture_output=True, text=True, check=False)
    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    if proc.returncode != 0:
        raise RuntimeError(f"command exited {proc.returncode}: {argv}\n{proc.stderr.strip()}")
    return elapsed_ms


def time_once(cmd: str) -> float:
    """Milliseconds that cmd takes in a bash -c."""
    return time_argv(["bash", "-c", cmd])


def evaluate(
    base_samples: list[float],
    head_samples: list[float],
    max_ratio: float,
    min_delta_ms: float,
) -> tuple[bool, dict]:
    """Return (passed, report_dict)."""
    base_med = statistics.median(base_samples)
    head_med = statistics.median(head_samples)
    base_ci = bootstrap_ci(base_samples)
    head_ci = bootstrap_ci(head_samples)
    ratio = (head_med / base_med) if base_med > 0 else 1.0
    delta_ms = head_med - base_med
    ci_separated = head_ci[0] > base_ci[1]
    regressed = (ratio > max_ratio) and (delta_ms > min_delta_ms) and ci_separated
    report = {
        "n_base": len(base_samples),
        "n_head": len(head_samples),
        "base_median_ms": round(base_med, 2),
        "head_median_ms": round(head_med, 2),
        "base_ci95_ms": [round(base_ci[0], 2), round(base_ci[1], 2)],
        "head_ci95_ms": [round(head_ci[0], 2), round(head_ci[1], 2)],
        "ratio": round(ratio, 3),
        "delta_ms": round(delta_ms, 2),
        "ci_separated": ci_separated,
        "regressed": regressed,
    }
    return (not regressed), report


def cmd_run(args: argparse.Namespace) -> int:
    # Warm-up one pair before collecting samples.
    time_once(args.base_cmd)
    time_once(args.head_cmd)
    base_samples: list[float] = []
    head_samples: list[float] = []
    for i in range(args.iters):
        if i % 2 == 0:
            base_samples.append(time_once(args.base_cmd))
            head_samples.append(time_once(args.head_cmd))
        else:
            head_samples.append(time_once(args.head_cmd))
            base_samples.append(time_once(args.base_cmd))
    ok, report = evaluate(base_samples, head_samples, args.max_ratio, args.min_delta_ms)
    print(json.dumps(report, indent=2))
    if not ok:
        print(
            f"FAIL perf-ab: head {report['head_median_ms']}ms vs base {report['base_median_ms']}ms "
            f"(+{report['delta_ms']}ms, {report['ratio']}x, non-overlapping 95% CIs)",
            file=sys.stderr,
        )
        return 1
    return 0


def cmd_compare(args: argparse.Namespace) -> int:
    base_data = json.loads(Path(args.base_json).read_text(encoding="utf-8"))
    head_data = json.loads(Path(args.head_json).read_text(encoding="utf-8"))
    ok, report = evaluate(
        [float(x) for x in base_data["samples_ms"]],
        [float(x) for x in head_data["samples_ms"]],
        args.max_ratio,
        args.min_delta_ms,
    )
    print(json.dumps(report, indent=2))
    return 0 if ok else 1


def measure_round(argv: list[str], args: argparse.Namespace) -> tuple[bool, dict, str]:
    """Time argv args.iters times: (within the target, figures, verdict line)."""
    spawns, samples = [], []
    for _ in range(args.iters):
        spawns.append(spawn_once())
        samples.append(time_argv(argv))
    median = round(statistics.median(samples), 2)
    ci95 = [round(x, 2) for x in bootstrap_ci(samples)]
    factor = runner_factor(spawns)
    figures = {args.name: median, f"{args.name}_ci95": ci95, "runner": factor}
    if factor > CAP:
        return False, figures, (
            f"FAIL {args.name}: this machine is {factor}x slower than the reference, too slow to judge")
    limit = round(args.max_ms * factor, 1)
    ok = median <= limit
    return ok, figures, (
        f"{'ok' if ok else 'FAIL'} {args.name}: median {median} ms "
        f"(target {args.max_ms:g} ms, here {limit:g} at {factor}x)")


def cmd_measure(args: argparse.Namespace) -> int:
    # Started directly, as a shell starts it: a bash -c around it adds a second
    # start, 4 to 6 ms on a Mac.
    argv = shlex.split(args.cmd)
    time_argv(argv)
    ok, figures, verdict = measure_round(argv, args)
    # A slow command is slow every time; a shared machine's slow spell is not.
    for again in range(2, args.rounds + 1):
        if ok:
            break
        print(f"{verdict}; round {again} of {args.rounds}", file=sys.stderr)
        time.sleep(args.pause)
        ok, figures, verdict = measure_round(argv, args)
    print(json.dumps(figures))
    print(verdict, file=sys.stderr)
    return 0 if ok else 1


def cmd_runner(args: argparse.Namespace) -> int:
    print(runner_factor([spawn_once() for _ in range(args.iters)]))
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="sub", required=True)

    p_run = sub.add_parser("run", help="run interleaved A/B commands")
    p_run.add_argument("--base-cmd", required=True)
    p_run.add_argument("--head-cmd", required=True)
    p_run.add_argument("--iters", type=int, default=20)
    p_run.add_argument("--max-ratio", type=float, default=1.15)
    p_run.add_argument("--min-delta-ms", type=float, default=10.0)
    p_run.set_defaults(func=cmd_run)

    p_cmp = sub.add_parser("compare", help="compare two JSON sample files")
    p_cmp.add_argument("base_json")
    p_cmp.add_argument("head_json")
    p_cmp.add_argument("--max-ratio", type=float, default=1.15)
    p_cmp.add_argument("--min-delta-ms", type=float, default=10.0)
    p_cmp.set_defaults(func=cmd_compare)

    p_one = sub.add_parser("measure", help="time one command against a target")
    p_one.add_argument("--name", required=True, help="metric name, ending in _ms")
    p_one.add_argument("--cmd", required=True)
    p_one.add_argument("--iters", type=int, default=30)
    p_one.add_argument("--max-ms", type=float, required=True)
    p_one.add_argument("--rounds", type=int, default=1, help="fail only when this many rounds in a row do")
    p_one.add_argument("--pause", type=float, default=10.0, help="seconds between two rounds")
    p_one.set_defaults(func=cmd_measure)

    p_fac = sub.add_parser("runner", help="print the runner factor")
    p_fac.add_argument("--iters", type=int, default=30)
    p_fac.set_defaults(func=cmd_runner)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
