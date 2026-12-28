#!/usr/bin/env python3
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
"""Validate CHANGELOG.md against Keep a Changelog 1.1.0 conventions."""

from __future__ import annotations

import itertools
import pathlib
import re
import sys

H2_VERSION_RE = re.compile(r"^## \[(\d+\.\d+\.\d+)\] - (\d{4}-\d{2}-\d{2})$")
H2_UNRELEASED_RE = re.compile(r"^## \[Unreleased\]$")
LINK_RE = re.compile(r"^\[(\d+\.\d+\.\d+|Unreleased)\]:\s+https://\S+$")
KAC_SECTIONS = frozenset({"Added", "Changed", "Deprecated", "Removed", "Fixed", "Security"})


def _parse_headings(lines: list[str]) -> tuple[list[str], list[str]]:
    versions: list[str] = []
    errors: list[str] = []
    seen: set[str] = set()
    for lineno, line in enumerate(lines, 1):
        if not line.startswith("## "):
            continue
        if H2_UNRELEASED_RE.match(line):
            continue
        m = H2_VERSION_RE.match(line)
        if not m:
            errors.append(f"line {lineno}: invalid release heading: {line!r}")
            continue
        ver = m.group(1)
        if ver in seen:
            errors.append(f"line {lineno}: duplicate release heading [{ver}]")
        seen.add(ver)
        versions.append(ver)
    return versions, errors


def _check_latest_sections(lines: list[str]) -> list[str]:
    in_latest = False
    errors: list[str] = []
    for lineno, line in enumerate(lines, 1):
        if line.startswith("## "):
            if in_latest:
                break
            in_latest = True
            continue
        if in_latest and line.startswith("### "):
            sec = line[4:].strip()
            if sec not in KAC_SECTIONS:
                errors.append(f"line {lineno}: non-standard section {sec!r} in latest release")
    return errors


def check_changelog(path: pathlib.Path) -> list[str]:
    if not path.is_file():
        return [f"missing changelog: {path}"]
    lines = path.read_text(encoding="utf-8").splitlines()
    errors: list[str] = []
    if not lines or lines[0] != "# Changelog":
        errors.append("line 1: expected '# Changelog'")
    versions, heading_errors = _parse_headings(lines)
    errors.extend(heading_errors)
    if not versions:
        errors.append("no versioned release headings found")
    order = [tuple(map(int, ver.split("."))) for ver in versions]
    for newer, older in itertools.pairwise(order):
        if newer < older:
            errors.append(f"[{'.'.join(map(str, older))}] is below an older release")
    links = {m.group(1) for line in lines if (m := LINK_RE.match(line))}
    for ver in versions:
        if ver not in links:
            errors.append(f"missing comparison/tag reference link for [{ver}]")
    errors.extend(_check_latest_sections(lines))
    return errors


def main(argv: list[str]) -> int:
    target = pathlib.Path(argv[1]) if len(argv) > 1 else pathlib.Path("CHANGELOG.md")
    errors = check_changelog(target)
    if errors:
        for err in errors:
            print(f"check-changelog: {err}", file=sys.stderr)
        return 1
    print(f"check-changelog: {target} OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
