#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Zero-dependency Rust supply-chain auditor for Cargo.lock files (P1.26).

Verifies every external crate comes from an allowed registry, carries a valid
64-hex SHA-256 checksum, is not in the denied list, and stays within the
crate-count ceiling declared in supply-chain/rust-policy.toml.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys
import tomllib

HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


def audit_lockfile(lock_path: pathlib.Path, policy: dict) -> tuple[int, list[str]]:
    data = tomllib.loads(lock_path.read_text(encoding="utf-8"))
    pkgs = data.get("package", [])
    allowed = set(policy.get("allowed_registries", []))
    require_sum = bool(policy.get("require_checksum", True))
    denied = set(policy.get("denied", []))
    max_crates = int(policy.get("max_crates", 1000))
    errors: list[str] = []

    if len(pkgs) > max_crates:
        errors.append(f"{lock_path}: {len(pkgs)} crates exceeds max_crates={max_crates}")

    for pkg in pkgs:
        name = pkg.get("name", "")
        ver = pkg.get("version", "")
        source = pkg.get("source")
        checksum = pkg.get("checksum", "")
        coord = f"{name}@{ver}"
        if coord in denied or name in denied:
            errors.append(f"{lock_path}: denied crate {coord}")
        if source is None:
            continue  # workspace/root crate
        if source not in allowed:
            errors.append(f"{lock_path}: disallowed source for {coord}: {source}")
        if require_sum and not HEX64_RE.match(checksum):
            errors.append(f"{lock_path}: missing or invalid checksum for {coord}")
    return len(pkgs), errors


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Audit Cargo.lock files against rust-policy.toml.")
    ap.add_argument("--root", default=".", help="Repository root")
    ap.add_argument("--policy", default="supply-chain/rust-policy.toml", help="Policy TOML path")
    ap.add_argument("lockfiles", nargs="*", help="Explicit Cargo.lock paths")
    args = ap.parse_args(argv)

    root = pathlib.Path(args.root).resolve()
    policy_path = pathlib.Path(args.policy)
    if not policy_path.is_absolute():
        policy_path = root / policy_path
    raw_policy = tomllib.loads(policy_path.read_text(encoding="utf-8"))
    policy = dict(raw_policy.get("policy", {}))
    policy["denied"] = raw_policy.get("denied", policy.get("denied", []))

    locks = [pathlib.Path(p) for p in args.lockfiles] if args.lockfiles else sorted(
        p for p in root.rglob("Cargo.lock") if "target" not in p.parts and ".git" not in p.parts
    )
    if not locks:
        print("check-rust-supply-chain: no Cargo.lock files found", file=sys.stderr)
        return 1

    all_errors: list[str] = []
    total = 0
    for lock in locks:
        count, errs = audit_lockfile(lock, policy)
        total += count
        all_errors.extend(errs)

    if all_errors:
        for e in all_errors:
            print(f"check-rust-supply-chain: {e}", file=sys.stderr)
        return 1
    print(f"check-rust-supply-chain: OK ({len(locks)} lockfile(s), {total} crate(s))")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
