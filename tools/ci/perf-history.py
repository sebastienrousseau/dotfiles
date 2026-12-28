#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Keep the measured speed targets over time, one JSON line per run.

usage: perf-history.py HISTORY.jsonl --commit SHA --date YYYY-MM-DD CURRENT.json [...]

Adds one line that merges the CURRENT files, and prints the last twelve runs as
a table for the job summary. Each metric is a median with its 95% interval in
<metric>_ci95. A second run of the same commit and day replaces the first.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

SHOWN = 12


def load(path: Path) -> list[dict]:
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def add(history: list[dict], entry: dict) -> list[dict]:
    same = (entry["date"], entry["commit"])
    return [e for e in history if (e["date"], e["commit"]) != same] + [entry]


def cell(entry: dict, metric: str) -> str:
    if metric not in entry:
        return ""
    low, high = entry.get(f"{metric}_ci95", ("?", "?"))
    return f"{entry[metric]} ({low} to {high})"


def table(history: list[dict]) -> str:
    recent = history[-SHOWN:]
    metrics = [k for k in recent[-1] if k.endswith("_ms")]
    rows = [["Date", "Commit", *metrics], ["---"] * (len(metrics) + 2)]
    rows += [[e["date"], e["commit"][:8], *(cell(e, m) for m in metrics)] for e in recent]
    return "\n".join("| " + " | ".join(row) + " |" for row in rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").splitlines()[0])
    parser.add_argument("history", type=Path)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--date", required=True)
    parser.add_argument("current", nargs="+", type=Path)
    args = parser.parse_args()
    entry = {"date": args.date, "commit": args.commit}
    for path in args.current:
        entry.update(json.loads(path.read_text(encoding="utf-8")))
    history = add(load(args.history), entry)
    args.history.write_text("".join(json.dumps(e) + "\n" for e in history), encoding="utf-8")
    print(table(history))
    return 0


if __name__ == "__main__":
    sys.exit(main())
