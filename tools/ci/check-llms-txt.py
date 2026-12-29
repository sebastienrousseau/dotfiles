#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check llms.txt, the index language models read before anything else.

Fails when it links a path that is not in the repository, names a `dot`
command that does not run, or lacks a domain of the command table with its
summary.
scripts/verify-release-versions checks the version in it.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LINK = re.compile(r"\]\(([^)\s]+)\)")
COMMAND = re.compile(r"`dot ([a-z][^`]*)`")
WORD = re.compile(r"^[a-z][a-z0-9-]*$")


def records(root: Path) -> list[list[str]]:
    lines = (root / "lib/dot/data/commands.txt").read_text(encoding="utf-8").splitlines()
    return [line.split("|") for line in lines if line and not line.startswith("#")]


def spellings(rows: list[list[str]]) -> set[str]:
    """What `dot` runs: built commands, objects, domains, shortcuts and the
    words a domain's entry takes itself."""
    runs = {"help", "help all", "help tour", "version"}
    runs |= {r[1] for r in rows if r[0] in ("dom", "obj") or (r[0] == "cmd" and r[2])}
    runs |= {r[1] for r in rows if r[0] == "alias" and r[2] == "shortcut"}
    return runs | {f"{r[1]} {word}" for r in rows if r[0] == "ent" for word in r[2].split()}


def spelled(command: str) -> str:
    """The words before the first option or placeholder."""
    words = []
    for word in command.split():
        if not WORD.match(word):
            break
        words.append(word)
    return " ".join(words)


def problems(root: Path) -> list[str]:
    text = (root / "llms.txt").read_text(encoding="utf-8")
    rows = records(root)
    runs = spellings(rows)
    named = [spelled(c) for c in COMMAND.findall(text)]
    out = [f"links {link}, which is not there" for link in LINK.findall(text)
           if "://" not in link and not (root / link.split("#")[0]).exists()]
    out += [f"names `dot {c}`, which is no command" for c in named if c not in runs]
    domains = [f"| `dot {r[1]}` | {r[-1]} |" for r in rows if r[0] == "dom"]
    return out + [f"lacks the line: {line}" for line in domains if line not in text.splitlines()]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=ROOT)
    found = problems(parser.parse_args().root)
    for problem in found:
        print(f"check-llms-txt: llms.txt {problem}", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
