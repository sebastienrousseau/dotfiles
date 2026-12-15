#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Zero-dependency OSV lockfile vulnerability scanner (P1.27).

Extracts pinned packages from every go.sum and Cargo.lock in the repository.
In --offline mode validates extraction without network; in --query mode posts
batches to https://api.osv.dev/v1/querybatch (or evaluates a local JSON
response via --mock-response for deterministic testing).
"""

from __future__ import annotations

import argparse
import json
import pathlib
import sys
import tomllib
import urllib.request

OSV_BATCH_URL = "https://api.osv.dev/v1/querybatch"


def _parse_go_sum(path: pathlib.Path) -> list[dict]:
    seen: set[tuple[str, str]] = set()
    queries: list[dict] = []
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        mod, ver = parts[0], parts[1].removesuffix("/go.mod")
        key = (mod, ver)
        if key not in seen:
            seen.add(key)
            queries.append({"package": {"ecosystem": "Go", "name": mod}, "version": ver})
    return queries


def _parse_cargo_lock(path: pathlib.Path) -> list[dict]:
    data = tomllib.loads(path.read_text(encoding="utf-8"))
    queries: list[dict] = []
    for pkg in data.get("package", []):
        if pkg.get("source") is None:
            continue
        queries.append({
            "package": {"ecosystem": "crates.io", "name": pkg["name"]},
            "version": pkg["version"],
        })
    return queries


def collect_queries(root: pathlib.Path) -> list[dict]:
    queries: list[dict] = []
    skip = {".git", "node_modules", "vendor", "target", "_build", "build"}
    for path in sorted(root.rglob("go.sum")):
        if not (skip & set(path.parts)):
            queries.extend(_parse_go_sum(path))
    for path in sorted(root.rglob("Cargo.lock")):
        if not (skip & set(path.parts)):
            queries.extend(_parse_cargo_lock(path))
    return queries


def _query_osv(queries: list[dict]) -> list[dict]:
    results: list[dict] = []
    for i in range(0, len(queries), 500):
        chunk = queries[i : i + 500]
        body = json.dumps({"queries": chunk}).encode("utf-8")
        req = urllib.request.Request(
            OSV_BATCH_URL,
            data=body,
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
            results.extend(payload.get("results", []))
    return results


def _find_vulns(queries: list[dict], results: list[dict]) -> list[str]:
    findings: list[str] = []
    for q, res in zip(queries, results):
        vulns = res.get("vulns") or []
        for v in vulns:
            pkg = q["package"]
            findings.append(f"{pkg['ecosystem']}:{pkg['name']}@{q['version']} -> {v.get('id', 'UNKNOWN')}")
    return findings


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Scan Go and Rust lockfiles against OSV.")
    ap.add_argument("--root", default=".", help="Repository root")
    ap.add_argument("--offline", action="store_true", help="Parse lockfiles without querying OSV API")
    ap.add_argument("--mock-response", default="", help="Local JSON response file for testing")
    args = ap.parse_args(argv)

    root = pathlib.Path(args.root).resolve()
    queries = collect_queries(root)
    if not queries:
        print("check-osv-lockfiles: no lockfile packages found", file=sys.stderr)
        return 1
    if args.offline:
        print(f"check-osv-lockfiles: offline OK ({len(queries)} package(s) parsed)")
        return 0

    if args.mock_response:
        results = json.loads(pathlib.Path(args.mock_response).read_text(encoding="utf-8")).get("results", [])
    else:
        results = _query_osv(queries)

    findings = _find_vulns(queries, results)
    if findings:
        for f in findings:
            print(f"check-osv-lockfiles: VULN {f}", file=sys.stderr)
        return 1
    print(f"check-osv-lockfiles: OK ({len(queries)} package(s) scanned, 0 vulnerabilities)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
