#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""MCP server pin and drift check (P2.18 / WP-N2).

Every server in the MCP registry that names a package must pin one exact
version of it. A server the registry calls hash-pinned must be in the package
lock, and both must name the same version: `dot doctor mcp` verifies hashes
against the lock, so a registry that moved on without it attests to a package
nobody verified. A remote server has no package, and must use https.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

# name==1.2.3 (PyPI), @scope/name@1.2.3 (npm), host/owner/repo@v1.2.3 (release)
EXACT = re.compile(r"^.+(==|@)v?\d+(\.\d+)+([-+.][0-9A-Za-z.-]+)?$")


def check_server(name: str, entry: dict, locked: dict) -> list[str]:
    """Return what is wrong with one registry entry."""
    package = str(entry.get("package") or "")
    if not package:
        url = str(entry.get("url") or "")
        return (
            []
            if url.startswith("https://")
            else [f"'{name}' names no package and no https url"]
        )
    errors = (
        []
        if EXACT.match(package)
        else [f"'{name}' does not pin one version: {package!r}"]
    )
    if name in locked:
        want = locked[name].get("package")
        if want != package:
            errors.append(
                f"'{name}' drifted: the registry names {package!r}, the lock {want!r}"
            )
    elif entry.get("verification") == "hash-pinned-package":
        errors.append(f"'{name}' is called hash-pinned but is not in the lock")
    return errors


def check(registry: dict, lock: dict) -> list[str]:
    """Return every pin and drift error across the registry and the lock."""
    servers = registry.get("servers") or {}
    locked = lock.get("packages") or {}
    if not servers:
        return ["the registry lists no servers"]
    errors = [
        e
        for name, entry in sorted(servers.items())
        for e in check_server(name, entry, locked)
    ]
    errors += [
        f"'{name}' is in the lock but not in the registry"
        for name in sorted(set(locked) - set(servers))
    ]
    return errors


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        description="Check that MCP servers are pinned and match the package lock."
    )
    ap.add_argument(
        "registry", type=pathlib.Path, help="the MCP registry (mcp-registry.json)"
    )
    ap.add_argument(
        "lock", type=pathlib.Path, help="the MCP package lock (mcp-lock.json)"
    )
    args = ap.parse_args(argv)
    registry, lock = (
        json.loads(p.read_text(encoding="utf-8")) for p in (args.registry, args.lock)
    )
    errors = check(registry, lock)
    for e in errors:
        print(f"check-mcp-drift: {e}", file=sys.stderr)
    if errors:
        return 1
    print(f"check-mcp-drift: OK ({len(registry['servers'])} servers)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
