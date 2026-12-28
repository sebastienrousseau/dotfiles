#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Enforce the per-lockfile third-party dependency baseline ratchet (AGENTS.md §11 / P1.26).

Counts third-party packages in every tracked lockfile and compares against
supply-chain/dependency-baseline.tsv. A lockfile exceeding its recorded count,
or a new unrecorded lockfile, fails the check. Dropping below the baseline is
allowed (the baseline only goes down).

Every package a manifest asks for itself (go.mod, package.json, Cargo.toml and
requirements*.in) also needs its reason in supply-chain/dependencies.tsv, and
a package nobody asks for any more must leave that file.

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
REQUIREMENTS_RE = re.compile(r"requirements.*\.txt")


def tracked_files(repo: Path) -> list[str]:
    out = subprocess.run(
        ["git", "-C", str(repo), "ls-files"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return sorted(out.splitlines())


def tracked_lockfiles(repo: Path) -> list[str]:
    return [
        rel
        for rel in tracked_files(repo)
        if Path(rel).name in LOCKFILE_NAMES or REQUIREMENTS_RE.fullmatch(Path(rel).name)
    ]


def direct_go(text: str) -> set[str]:
    lines = re.findall(r"^(?:require )?\s*([\w.-]+\.[\w.-]+/\S+) v\S+(.*)$", text, re.M)
    return {name for name, rest in lines if "// indirect" not in rest}


def direct_npm(text: str) -> set[str]:
    data = json.loads(text)
    return {name for key, value in data.items() if key.endswith("ependencies") for name in value}


def direct_cargo(text: str) -> set[str]:
    data = tomllib.loads(text)
    return {
        name
        for key, value in data.items()
        if key.endswith("dependencies")
        for name, spec in value.items()
        if not (isinstance(spec, dict) and "path" in spec)
    }


def direct_python(text: str) -> set[str]:
    return set(re.findall(r"^([A-Za-z0-9][\w.-]*)", text, re.M))


MANIFESTS = (
    (re.compile(r"go\.mod"), direct_go),
    (re.compile(r"package\.json"), direct_npm),
    (re.compile(r"Cargo\.toml"), direct_cargo),
    (re.compile(r"requirements.*\.in"), direct_python),
)


def direct_dependencies(repo: Path) -> dict[str, str]:
    """Each package a tracked manifest asks for, with one that does."""
    return {
        package: rel
        for rel in tracked_files(repo)
        for pattern, direct in MANIFESTS
        if pattern.fullmatch(Path(rel).name)
        for package in direct((repo / rel).read_text(encoding="utf-8"))
    }


def inventory_errors(repo: Path) -> list[str]:
    path = repo / "supply-chain/dependencies.tsv"
    lines = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
    rows = dict(ln.partition("\t")[::2] for ln in lines if ln and not ln.startswith("#"))
    direct = direct_dependencies(repo)
    return [
        f"{package} ({rel}): say why it is needed in supply-chain/dependencies.tsv"
        for package, rel in sorted(direct.items())
        if not rows.get(package, "").strip()
    ] + [
        f"{package}: nothing asks for it; take it out of supply-chain/dependencies.tsv"
        for package in sorted(rows.keys() - direct.keys())
    ]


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
    if REQUIREMENTS_RE.fullmatch(name):
        return len(re.findall(r"^[A-Za-z0-9][\w.-]*==", text, re.M))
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
    errors += inventory_errors(args.repo)
    for err in errors:
        print(f"dependency-baseline: {err}", file=sys.stderr)
    if not errors:
        print(f"dependency-baseline: {len(counts)} lockfiles within baseline (total={sum(counts.values())})")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
