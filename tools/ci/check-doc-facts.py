#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check statements in the documents against the files they are about.

Each rule below is a statement that was once wrong. A page that says it again
fails with its file and line, and what is true.

Usage: check-doc-facts.py [--root DIR]
Exit codes: 0 all true; 1 one line per problem.
"""

from __future__ import annotations

import argparse
import re
import sys
from collections.abc import Iterator
from pathlib import Path

# Pages that record what was once true, or belong to somebody else's project.
HISTORY = ("CHANGELOG.md", "docs/archive/", "docs/adr/", "docs/articles/", "docs/GOLD-STANDARD-AUDIT.md",
           "docs/IMPLEMENTATION-PLAN.md", "docs/operations/HARD_AUDIT_2026.md", "docs/operations/RFC_",
           "docs/operations/ROADMAP", "defaults/Code/", "tests/")


def paragraphs(text: str) -> Iterator[tuple[int, str]]:
    """(number of its first line, text) of each block between blank lines."""
    for block in re.finditer(r"(?:.*\S.*(?:\n|$))+", text):
        yield text.count("\n", 0, block.start()) + 1, block[0]


def current(root: Path) -> Iterator[tuple[str, int, str]]:
    """(page, line number, paragraph) of every document a reader takes as current."""
    for folder in (".", "docs", "defaults", "install", "examples"):
        found = (root / folder).glob("*.md") if folder == "." else (root / folder).rglob("*.md")
        for path in sorted(found):
            page = path.relative_to(root).as_posix()
            if page.startswith(HISTORY):
                continue
            for number, text in paragraphs(path.read_text(encoding="utf-8")):
                yield page, number, text


def typed_pull(root: Path) -> Iterator[str]:
    """`git pull` as the way to update. install.sh leaves a checkout at a
    release tag, where it answers "Already up to date" and changes nothing."""
    warned = re.compile(r"Do not run `git pull`|check nothing|\| `gp` \|")
    for page, number, text in current(root):
        if re.search(r"\bgit pull\b", text) and not warned.search(text):
            yield f"{page}:{number}: `git pull` updates nothing on an installed copy: say `dot update`"


RULES = (typed_pull,)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    root = parser.parse_args().root
    problems = [problem for rule in RULES for problem in rule(root)]
    for problem in problems:
        print(problem, file=sys.stderr)
    if not problems:
        print(f"doc facts: {len(RULES)} rules hold")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
