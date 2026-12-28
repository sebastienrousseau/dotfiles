#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Turn the shell blocks of a guide into scripts, so a test runs what a reader
would type (P1.40).

    guide_blocks.py GUIDE.md OUTDIR

Writes three scripts of ```sh blocks, in the guide's order: migrate.sh, then
cleanup.sh (a section named "Clean up" or "Retire ...") and rollback.sh
("Rolling back"). Each block starts with a comment naming
its line. A block that cannot run in a test has a comment right above it, which
is printed:

    <!-- not tested: clones your repository from GitHub -->

Any other placeholder in a block (<date>, yourusername) is an error: a reader
could not run it either.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

SKIP = re.compile(r"^<!-- not tested: (.+) -->$")
PLACEHOLDER = re.compile(r"<[a-z][a-z -]*>|\byour[a-z]+\b")
PARTS = ("migrate", "cleanup", "rollback")


def part_of(heading: str) -> str:
    if re.search(r"rolling back", heading, re.IGNORECASE):
        return "rollback"
    return "cleanup" if re.search(r"^## \d+\. (clean up|retire)", heading, re.IGNORECASE) else "migrate"


def blocks(text: str) -> list[tuple[str, int, str | None, list[str]]]:
    """(part, line, reason it is not tested or None, code) of each sh block."""
    found, part, before, code = [], "migrate", "", None
    for number, line in enumerate(text.splitlines(), 1):
        if code is not None:
            if line == "```":
                code = None
            elif found and found[-1][3] is code:
                code.append(line)
            continue
        if line.startswith("```"):
            code = []
            if line == "```sh":
                skip = SKIP.match(before)
                found.append((part, number, skip and skip.group(1), code))
        elif line.startswith("## "):
            part = part_of(line)
        before = line or before
    return found


def main(argv: list[str]) -> int:
    guide, out = Path(argv[0]), Path(argv[1])
    scripts: dict[str, list[str]] = {part: [] for part in PARTS}
    wrong = []
    for part, number, reason, code in blocks(guide.read_text(encoding="utf-8")):
        if reason:
            print(f"  not tested: {guide.name}:{number}: {reason}")
            continue
        wrong += [f"{guide.name}:{number + i}: placeholder in a command: {line}"
                  for i, line in enumerate(code, 1) if PLACEHOLDER.search(line.split("#")[0])]
        scripts[part] += [f"# {guide.name}:{number}", *code]
    for part, lines in scripts.items():
        (out / f"{part}.sh").write_text("\n".join(lines) + "\n", encoding="utf-8")
    for line in wrong:
        print(line, file=sys.stderr)
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
