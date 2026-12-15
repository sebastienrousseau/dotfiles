#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""MCP supply-chain pin and tool-definition drift auditor (P2.18 / WP-N2).

Verifies every server in an MCP registry JSON file pins an explicit version
(rejecting 'latest', '*', or empty versions) and optionally checks a SHA-256
digest of the canonicalized registry to catch silent tool-definition drift.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import sys

UNPINNED = {"", "latest", "*", "main", "master", "head"}


def _iter_servers(data: object) -> list[tuple[str, dict]]:
    if isinstance(data, dict):
        if isinstance(data.get("servers"), dict):
            return [(k, v) for k, v in sorted(data["servers"].items()) if isinstance(v, dict)]
        if isinstance(data.get("servers"), list):
            return [(str(s.get("name", i)), s) for i, s in enumerate(data["servers"]) if isinstance(s, dict)]
        return [(k, v) for k, v in sorted(data.items()) if isinstance(v, dict)]
    return []


def audit_registry(path: pathlib.Path) -> tuple[str, int, list[str]]:
    data = json.loads(path.read_text(encoding="utf-8"))
    canonical = json.dumps(data, sort_keys=True, separators=(",", ":")).encode("utf-8")
    digest = hashlib.sha256(canonical).hexdigest()
    servers = _iter_servers(data)
    errors: list[str] = []
    if not servers:
        errors.append(f"{path}: no MCP server entries found")
    for name, entry in servers:
        ver = str(entry.get("version") or entry.get("pin") or "").strip().lower()
        if ver in UNPINNED:
            errors.append(f"{path}: server '{name}' has unpinned version {ver!r}")
    return digest, len(servers), errors


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Audit MCP registry pins and detect tool-definition drift.")
    ap.add_argument("registry", help="Path to MCP registry JSON file")
    ap.add_argument("--expected-sha256", default="", help="Expected canonical SHA-256 digest")
    args = ap.parse_args(argv)

    digest, count, errors = audit_registry(pathlib.Path(args.registry))
    if args.expected_sha256 and digest != args.expected_sha256:
        errors.append(f"tool-definition drift detected: got {digest}, expected {args.expected_sha256}")
    if errors:
        for e in errors:
            print(f"check-mcp-drift: {e}", file=sys.stderr)
        return 1
    print(f"check-mcp-drift: OK ({count} server(s), sha256={digest})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
