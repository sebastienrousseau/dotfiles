#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Reject benchmark scripts that hide command crashes (P1.47).

A benchmark running `hyperfine -i` or `hyperfine --ignore-failure` times a
crashing binary and reports a fast pass. Scan benches/ and tools/ci/*bench*
and fail if any non-comment line uses hyperfine's ignore-failure flag.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BAD_HYPERFINE_RE = re.compile(r"\bhyperfine\b[^\n#]*(?:\s-i\b|\s--ignore-failure\b)")


def scan_files(paths: list[Path]) -> list[str]:
    violations: list[str] = []
    for path in paths:
        if not path.is_file():
            continue
        for lineno, line in enumerate(
            path.read_text(encoding="utf-8", errors="replace").splitlines(), 1
        ):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                continue
            if BAD_HYPERFINE_RE.search(line):
                violations.append(
                    f"{path}:{lineno}: hyperfine with -i/--ignore-failure hides crashes"
                )
    return violations


def target_files(repo: Path) -> list[Path]:
    found: list[Path] = []
    benches = repo / "benches"
    if benches.is_dir():
        found.extend(sorted(benches.glob("*.sh")))
    tools_ci = repo / "tools/ci"
    if tools_ci.is_dir():
        found.extend(sorted(tools_ci.glob("*bench*.sh")))
    return found


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("files", nargs="*", type=Path)
    args = parser.parse_args(argv)
    paths = args.files if args.files else target_files(args.repo)
    violations = scan_files(paths)
    for v in violations:
        print(v, file=sys.stderr)
    return 1 if violations else 0


if __name__ == "__main__":
    sys.exit(main())
