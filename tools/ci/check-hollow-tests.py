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

A call of an assertion that neither the test nor tests/framework defines fails
too: bash prints "command not found", counts nothing and goes on.

So does a test with assertions that never says how they went: the runner reads
the RESULTS line, and a file without one that exits 0 counts as nothing at all,
also when an assertion in it failed.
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
DEFINED_RE = re.compile(r"^[ \t]*(assert_\w+)[ \t]*\(\)", re.MULTILINE)
OWN_VERDICT_RE = re.compile(r"TESTS_(?:PASSED|FAILED)(?:\+\+|\+?=)|\bfm_expect_\w+")
# How a test reports: a RESULTS line, a framework's last call, or an exit
# status taken from the count of failures.
SUMMARY_RE = re.compile(
    r"RESULTS:|\b(?:print|test)_summary\b|_(?:finish|results)\b|\[\[ \"?\$\{?TESTS_FAILED\b"
)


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


def is_silent(text: str) -> bool:
    """Whether a test has assertions and does not report how they went."""
    text = COMMENT_RE.sub("", text)
    return bool(ASSERT_RE.search(text)) and not SUMMARY_RE.search(text)


def unknown_assertions(text: str, known: set[str]) -> list[str]:
    """The assertions a test calls that are defined neither in it nor in KNOWN."""
    text = COMMENT_RE.sub("", text)
    called = {name for name, rest in ASSERT_RE.findall(text) if not rest.startswith(("=", "("))}
    return sorted(called - known - set(DEFINED_RE.findall(text)))


def framework_assertions() -> set[str]:
    """What tests/framework defines, beside this script's own tree."""
    framework = Path(__file__).resolve().parents[2] / "tests" / "framework"
    return {name for path in framework.glob("*.sh") for name in DEFINED_RE.findall(path.read_text(encoding="utf-8"))}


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
    texts = {path: path.read_text(encoding="utf-8", errors="replace") for path in tests}
    hollow = [path for path in tests if is_hollow(texts[path])]
    silent = [path for path in tests if is_silent(texts[path])]
    known = framework_assertions()
    unknown = [(path, name) for path in tests for name in unknown_assertions(texts[path], known)]
    for path in hollow:
        print(f"{path}: asserts only that files exist or that true is true", flush=True)
    for path in silent:
        print(f"{path}: never prints its result; end it with print_summary", flush=True)
    for path, name in unknown:
        print(f"{path}: calls {name}, which nothing defines", flush=True)
    print(f"hollow tests: {len(hollow)} of {len(tests)} checked", file=sys.stderr)
    if hollow:
        print(
            "Assert what the code printed, exited with or wrote; or delete the\n"
            "test if another proves the same.",
            file=sys.stderr,
        )
    return 1 if hollow or silent or unknown else 0


if __name__ == "__main__":
    sys.exit(main())
