#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Reject benchmarks that hide the failure of what they time (P1.47).

A command that crashes at once is fast. hyperfine stops on one, unless it is
told to go on (`-i`, `--ignore-failure`) or its own failure is thrown away
(`|| true`, `|| echo 0`), also inside the command it times. Scans benches/,
the benchmark scripts of tools/ci/ and plugins/doctor/libexec/, and the
workflows.
"""

from __future__ import annotations

import argparse
import re
import sys
from collections.abc import Iterator
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGETS = ("benches/*.sh", "tools/ci/*bench*.sh", "plugins/doctor/libexec/*bench*.sh", ".github/workflows/*.yml")
QUOTED_RE = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"")
IGNORE_RE = re.compile(r"\s(?:-[A-Za-z]?i|--ignore-failure)(?=[\s=]|$)")
DISCARD_RE = re.compile(r"\|\|\s*(?:true|:|echo|printf|(?:exit|return)\s+0)(?=[\s;)}]|$)")


def commands(text: str) -> Iterator[tuple[int, str]]:
    """Each command line with its first line's number: comments left out and
    lines that end in a backslash, a pipe (not YAML's `run: |`), && or ||
    joined to the next."""
    start, joined = 0, ""
    for number, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("#"):
            continue
        start = start if joined else number
        joined += line.rstrip().removesuffix("\\") + " "
        if not re.search(r"(?:\\|(?<!: )\||&&)$", line.rstrip()):
            yield start, joined
            joined = ""
    if joined:
        yield start, joined


def fault(command: str) -> str | None:
    """Why this command line hides a failure from hyperfine, or None."""
    timed = command[command.index("hyperfine") :]
    if any(DISCARD_RE.search(text[1:-1]) for text in QUOTED_RE.findall(timed)):
        return "the timed command throws its failure away"
    bare = QUOTED_RE.sub('""', timed).split(";")[0]
    if IGNORE_RE.search(bare):
        return "hyperfine with -i/--ignore-failure hides crashes"
    if DISCARD_RE.search(bare):
        return "the failure of hyperfine is thrown away"
    return None


def scan(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8", errors="replace")
    faults = ((number, fault(line)) for number, line in commands(text) if re.search(r"\bhyperfine\s+-", line))
    return [f"{path}:{number}: {why}" for number, why in faults if why]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("files", nargs="*", type=Path)
    args = parser.parse_args(argv)
    paths = args.files or [path for glob in TARGETS for path in sorted(args.repo.glob(glob))]
    violations = [violation for path in paths for violation in scan(path)]
    for violation in violations:
        print(violation, file=sys.stderr)
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
