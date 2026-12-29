#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Compare what a command costs in two trees: instructions and peak memory.

usage: perf-cost-ab.py BASE_TREE HEAD_TREE [--max-pct 5] -- CASE [CASE ...]

A CASE is the arguments of bin/dot, as one word: '--version' 'help' 'agent mode'.
Time on a shared runner moves by 70 to 90%; these two do not, so a small change
in either is a change in the code. Instructions are counted by valgrind over the
command and every process it starts; memory is the largest process's peak. Linux
only: needs valgrind and GNU time.

Exit: 0 within the limit, 1 a cost grew by more than --max-pct, 2 not measured.
"""

from __future__ import annotations

import argparse
import os
import re
import statistics
import subprocess
import sys
import tempfile
from pathlib import Path

# Linux counts resident pages per CPU and adds them up late, so one run's peak
# moves by 7%, and the lowest of a few by 5%, the limit. The middle one of this
# many moves by under 1%.
MEMORY_RUNS = 21
GNU_TIME = os.environ.get("GNU_TIME", "/usr/bin/time")
REFS = re.compile(r"I\s+refs:\s+([\d,]+)")


def sandbox(home: str) -> dict[str, str]:
    """An environment that reads nothing from the caller's home."""
    env = {k: v for k, v in os.environ.items() if not k.startswith(("XDG_", "DOT"))}
    return {**env, "HOME": home, "NO_COLOR": "1", "DOTFILES_NONINTERACTIVE": "1"}


def run(command: list[str], home: str) -> int:
    """Run once with no input and no output; return the exit status."""
    quiet = subprocess.DEVNULL
    return subprocess.run(command, stdin=quiet, stdout=quiet, stderr=quiet,
                          env=sandbox(home), check=False).returncode


def peak_memory(command: list[str], home: str) -> int:
    """Peak memory in KiB of the largest process. GNU time starts the command:
    a process started from here would report Python's own memory as its peak."""
    with tempfile.NamedTemporaryFile("r") as out:
        run([GNU_TIME, "-f", "%M", "-o", out.name, *command], home)
        return int(out.read().split()[-1])


def instructions(command: list[str], home: str) -> int:
    """Instructions executed by the command and every process it starts."""
    with tempfile.TemporaryDirectory() as logs:
        code = run(["valgrind", "--tool=cachegrind", "--cache-sim=no", "--trace-children=yes",
                    "--cachegrind-out-file=/dev/null", f"--log-file={logs}/%p", *command], home)
        text = "".join(p.read_text(errors="replace") for p in Path(logs).iterdir())
    if code != 0:
        raise RuntimeError(f"valgrind exited {code}")
    return sum(int(n.replace(",", "")) for n in REFS.findall(text))


def cost(tree: str, case: str) -> dict[str, int]:
    """Both costs of one case in one tree. The first run warms its caches."""
    command = ["bash", f"{tree}/bin/dot", *case.split()]
    with tempfile.TemporaryDirectory() as home:
        code = run(command, home)
        if code != 0:
            raise RuntimeError(f"dot {case} exited {code} in {tree}")
        return {
            "peak memory (KiB)": int(statistics.median(peak_memory(command, home) for _ in range(MEMORY_RUNS))),
            "instructions": min(instructions(command, home) for _ in range(2)),
        }


def compare(case: str, base: dict[str, int], head: dict[str, int], limit: float) -> list[str]:
    """Print one line per cost; return the names of those over the limit."""
    over = []
    for name, before in base.items():
        if not before or not head[name]:
            raise RuntimeError(f"no {name} for dot {case}")
        change = round(100 * (head[name] / before - 1), 6)
        verdict = "FAIL" if change > limit else "ok"
        if verdict == "FAIL":
            over.append(name)
        print(f"{verdict} dot {case}: {name} {before:,} -> {head[name]:,} ({change:+.1f}%, limit +{limit:g}%)")
    return over


def main() -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("base")
    parser.add_argument("head")
    parser.add_argument("--max-pct", type=float, default=5.0)
    parser.add_argument("cases", nargs="+", metavar="CASE")
    args = parser.parse_args()
    over: list[str] = []
    try:
        for case in args.cases:
            over += compare(case, cost(args.base, case), cost(args.head, case), args.max_pct)
    except (OSError, RuntimeError, IndexError, ValueError) as error:
        print(f"perf-cost-ab: {error}", file=sys.stderr)
        return 2
    return 1 if over else 0


if __name__ == "__main__":
    sys.exit(main())
