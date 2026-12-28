#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Reject tests that pass whatever the code does.

A hollow test runs a script with its output thrown away and `|| true`, then
asserts that a file exists: one it made itself, or the script. It passes when
the script is broken, and reports coverage nobody has.

    tools/ci/check-hollow-tests.py               # every tests/**/test_*.sh
    tools/ci/check-hollow-tests.py tests/x.sh    # only these

A test fails here when it has assertions and each of them only says that a
file or directory exists, that `true` is true, or that a word equals itself.
One assertion on output, an exit status or a file's content is enough. Tests
that judge in another way are not read as hollow: those that count
TESTS_PASSED or TESTS_FAILED themselves, use the feature-matrix checks
(fm_expect_*), or have no assertion and leave the verdict to an exit status,
like the wrappers of a Python test.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

COMMENT_RE = re.compile(r"^\s*#.*$", re.MULTILINE)
# An assertion where a command can start, and the rest of its line.
ASSERT_RE = re.compile(r"(?:^|[;&|({!]|\b(?:then|else|do))[ \t]*(assert_\w+)\b[ \t]*(.*)", re.MULTILINE)
EXISTENCE = {"assert_file_exists", "assert_dir_exists"}
# What assert_true is given when it checks nothing more: true, or a -f test.
TRUE_RE = re.compile(r"""(["']?)(?:true|:|1|\[\[?\s+-[defrx]\s+[^&|]*?\s\]\]?|test\s+-[defrx]\s+[^&|]*?)\1(?:\s|$)""")
FALSE_RE = re.compile(r"""(["']?)false\1(?:\s|$)""")
SAME_RE = re.compile(r"""(["']?)([\w.-]*)\1\s+(["']?)\2\3(?:\s|$)""")
EMPTY_CHECKS = {
    "assert_true": TRUE_RE,
    "assert_false": FALSE_RE,
    "assert_equals": SAME_RE,
}
OWN_VERDICT_RE = re.compile(r"TESTS_(?:PASSED|FAILED)(?:\+\+|\+?=)|\bfm_expect_\w+")


def is_empty(name: str, arguments: str) -> bool:
    """Whether this assertion holds whatever the code under test does."""
    if name in EXISTENCE:
        return True
    pattern = EMPTY_CHECKS.get(name)
    return bool(pattern and pattern.match(arguments))


def is_hollow(text: str) -> bool:
    """Whether a test has assertions and all of them are empty."""
    text = COMMENT_RE.sub("", text).replace("\\\n", " ")
    if OWN_VERDICT_RE.search(text):
        return False
    found = ASSERT_RE.findall(text)
    return bool(found) and all(is_empty(name, rest) for name, rest in found)


def tests_in(root: Path) -> list[Path]:
    return sorted(
        path
        for path in (root / "tests").rglob("test_*.sh")
        if path.is_file() and not {"framework", "fixtures"} & set(path.relative_to(root).parts)
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--root", default=".", type=Path)
    parser.add_argument("files", nargs="*", type=Path, help="only these tests")
    args = parser.parse_args(argv)

    tests = args.files or tests_in(args.root)
    if not tests:
        print(f"no tests/**/test_*.sh in {args.root.resolve()}", file=sys.stderr)
        return 2
    hollow = [path for path in tests if is_hollow(path.read_text(encoding="utf-8", errors="replace"))]
    for path in hollow:
        print(f"{path}: asserts only that files exist or that true is true", flush=True)
    print(f"hollow tests: {len(hollow)} of {len(tests)} checked", file=sys.stderr)
    if hollow:
        print(
            "Assert what the code printed, exited with or wrote; or delete the\n"
            "test if another proves the same.",
            file=sys.stderr,
        )
    return 1 if hollow else 0


if __name__ == "__main__":
    sys.exit(main())
