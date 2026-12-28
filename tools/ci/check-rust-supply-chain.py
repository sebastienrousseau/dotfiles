#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Hold every Cargo.lock to the crates somebody reviewed (P1.26).

supply-chain/rust-policy.toml lists the accepted crates by name. A crate that
is not on the list fails, wherever it stands in the tree of dependencies, and
so does a listed crate no lockfile uses any more: swapping one crate for
another is two failures, not a count that still adds up. Every crate must
come from the one accepted registry with its SHA-256.

A new version of an accepted crate passes: its checksum is in Cargo.lock and
check-osv-lockfiles.py asks osv.dev about it.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys
import tomllib

HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


def check_crate(pkg: dict, policy: dict) -> list[str]:
    """Return what is wrong with one [[package]] of a lockfile."""
    name, version, source = pkg["name"], pkg["version"], pkg.get("source")
    coord = f"{name} {version}"
    if source is None:  # a path in this repository, not a download
        return (
            []
            if name in policy["own"]
            else [f"{coord} has no source and is not in `own`"]
        )
    problems = []
    if name not in policy["crates"]:
        problems.append(
            f"{coord} is a new crate. Review it (https://crates.io/crates/{name}, "
            f"and `cargo tree -i {name}` for what needs it), then add "
            f'"{name}" to `crates` in supply-chain/rust-policy.toml'
        )
    if source != policy["registry"]:
        problems.append(f"{coord} comes from {source}, not {policy['registry']}")
    if not HEX64_RE.match(pkg.get("checksum", "")):
        problems.append(f"{coord} has no SHA-256 checksum")
    if name in policy["denied"] or f"{name}@{version}" in policy["denied"]:
        problems.append(f"{coord} is denied")
    return problems


def check(locks: list[pathlib.Path], policy: dict) -> tuple[int, list[str]]:
    """Return the number of crates and every problem over all lockfiles."""
    problems: list[str] = []
    used: set[str] = set()
    count = 0
    for lock in locks:
        packages = tomllib.loads(lock.read_text(encoding="utf-8")).get("package", [])
        count += len(packages)
        used |= {p["name"] for p in packages}
        problems += [f"{lock}: {e}" for p in packages for e in check_crate(p, policy)]
    listed = set(policy["crates"]) | set(policy["own"])
    problems += [
        f"{name} is accepted but no Cargo.lock uses it: remove it from "
        "supply-chain/rust-policy.toml"
        for name in sorted(listed - used)
    ]
    return count, problems


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Hold Cargo.lock to the accepted crates.")
    ap.add_argument("--root", type=pathlib.Path, default=pathlib.Path("."))
    root = ap.parse_args(argv).root.resolve()

    policy = tomllib.loads(
        (root / "supply-chain" / "rust-policy.toml").read_text(encoding="utf-8")
    )
    locks = sorted(
        p
        for p in root.rglob("Cargo.lock")
        if not {"target", ".git"} & set(p.relative_to(root).parts)
    )
    if not locks:
        print("check-rust-supply-chain: no Cargo.lock found", file=sys.stderr)
        return 1
    count, problems = check(locks, policy)
    for problem in problems:
        print(f"check-rust-supply-chain: {problem}", file=sys.stderr)
    if problems:
        return 1
    print(f"check-rust-supply-chain: OK ({len(locks)} lockfile(s), {count} crates)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
