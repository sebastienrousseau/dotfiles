#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Fail when a workflow discards the test suite's exit code (WP-Q6.11, F7).

A step running ``tests/framework/test_runner.sh ... || true`` (or ``|| :``)
stays green whatever fails. Record the code instead (``|| rc=$?``) or let
the step fail; a leg that is known red belongs in ``continue-on-error``, where
its state still shows.

Usage: check-suite-exit-codes.py [WORKFLOW_DIR]  (default .github/workflows)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

SUITE = "test_runner.sh"
DISCARD = re.compile(r"\|\|\s*(true|:)(\s|;|$)")


def logical_lines(text: str):
    """Yield (first line number, line) with backslash continuations joined."""
    start, parts = 0, []
    for number, line in enumerate(text.splitlines(), 1):
        if not parts:
            start = number
        stripped = line.rstrip()
        if stripped.endswith("\\"):
            parts.append(stripped[:-1])
            continue
        parts.append(line)
        yield start, " ".join(parts)
        parts = []
    if parts:
        yield start, " ".join(parts)


def violations(path: Path):
    """The lines of <path> that run the suite and discard its exit code."""
    for number, line in logical_lines(path.read_text(encoding="utf-8")):
        at = line.find(SUITE)
        if at >= 0 and DISCARD.search(line, at):
            yield f"{path}:{number}: {line.strip()}"


def main(argv: list[str]) -> int:
    if len(argv) > 2:
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 2
    root = Path(argv[1] if len(argv) == 2 else ".github/workflows")
    if not root.is_dir():
        print(f"check-suite-exit-codes: no directory {root}", file=sys.stderr)
        return 2
    found = [v for f in sorted(root.glob("*.y*ml")) for v in violations(f)]
    for v in found:
        print(f"::error::the test suite's exit code is discarded: {v}")
    if found:
        print("Record it (|| rc=$?) or let the step fail; use continue-on-error for a known-red leg.")
        return 1
    print(f"check-suite-exit-codes: no workflow in {root} discards the suite's exit code")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
