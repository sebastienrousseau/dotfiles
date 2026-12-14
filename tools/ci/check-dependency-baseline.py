#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Enforce the per-lockfile third-party dependency baseline ratchet (AGENTS.md §11 / P1.26).

Counts third-party packages in every tracked lockfile and compares against
supply-chain/dependency-baseline.tsv. A lockfile exceeding its recorded count,
or a new unrecorded lockfile, fails the check. Dropping below the baseline is
allowed (the baseline only goes down).

Usage:
  python3 tools/ci/check-dependency-baseline.py                   # CI check
  python3 tools/ci/check-dependency-baseline.py --write-baseline  # record counts
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LOCKFILE_NAMES = {
    "Cargo.lock",
    "flake.lock",
    "go.sum",
    "mise.lock",
    "package-lock.json",
}


def tracked_lockfiles(repo: Path) -> list[str]:
    out = subprocess.run(
        ["git", "-C", str(repo), "ls-files"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return sorted(
        ln for ln in out.splitlines() if Path(ln).name in LOCKFILE_NAMES
    )


def count_lockfile(path: Path) -> int:
    name = path.name
    text = path.read_text(encoding="utf-8")
    if name == "go.sum":
        mods = {
            ln.split()[0]
            for ln in text.splitlines()
            if ln.strip() and not ln.strip().startswith("#")
        }
        return len(mods)
    if name == "Cargo.lock":
        data = tomllib.loads(text)
        return len(data.get("package") or [])
    if name == "flake.lock":
        data = json.loads(text)
        return len(data.get("nodes") or {})
    if name == "package-lock.json":
        data = json.loads(text)
        pkgs = data.get("packages") or {}
        return sum(1 for k in pkgs if k != "")
    if name == "mise.lock":
        return len(re.findall(r"^\[tools\.", text, re.M))
    return 0


def load_baseline(path: Path) -> dict[str, int]:
    res: dict[str, int] = {}
    if not path.is_file():
        return res
    for ln in path.read_text(encoding="utf-8").splitlines():
        ln = ln.split("#", 1)[0].strip()
        if not ln:
            continue
        parts = ln.split()
        res[parts[0]] = int(parts[1])
    return res


def write_baseline(path: Path, counts: dict[str, int]) -> None:
    # REUSE-IgnoreStart -- generated file header template, not a declaration
    lines = [
        "# SPDX-License-Identifier: Apache-2.0 OR MIT",
        "# Copyright (c) 2015-2026 Sebastien Rousseau",
        "# Third-party dependency baseline per lockfile (AGENTS.md §11 / REPO-STANDARD C7).",
        "# Format: <lockfile_path> <max_package_count>",
    ]
    # REUSE-IgnoreEnd
    for rel, count in sorted(counts.items()):
        lines.append(f"{rel}\t{count}")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--baseline", type=Path, default=None)
    parser.add_argument("--write-baseline", action="store_true")
    args = parser.parse_args(argv)
    baseline_path = args.baseline or (args.repo / "supply-chain/dependency-baseline.tsv")
    counts = {rel: count_lockfile(args.repo / rel) for rel in tracked_lockfiles(args.repo)}
    if args.write_baseline:
        write_baseline(baseline_path, counts)
        print(f"wrote {len(counts)} lockfile baseline(s) to {baseline_path}")
        return 0
    baseline = load_baseline(baseline_path)
    errors: list[str] = []
    for rel, count in sorted(counts.items()):
        if rel not in baseline:
            errors.append(f"{rel}: unrecorded lockfile ({count} packages)")
        elif count > baseline[rel]:
            errors.append(f"{rel}: {count} packages exceeds baseline {baseline[rel]}")
    for err in errors:
        print(f"dependency-baseline: {err}", file=sys.stderr)
    if not errors:
        print(f"dependency-baseline: {len(counts)} lockfiles within baseline (total={sum(counts.values())})")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
