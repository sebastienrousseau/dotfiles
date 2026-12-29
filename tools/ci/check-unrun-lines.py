#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Every line of our shell, Python and Go is run by a test, or listed with the reason.

    tools/ci/check-unrun-lines.py --shell coverage/lcov.info
    tools/ci/check-unrun-lines.py --python OUT              # as python_coverage.py wrote it
    tools/ci/check-unrun-lines.py --go core cov.out         # as go-coverage.sh wrote it

The list is tools/ci/unrun-lines.toml. It names a line by its text, so moving it
changes nothing, and "*" is a whole Go file that is not built on this system. The
check fails when a line that no test ran is not listed, and when a listed one is
run after all or is gone. Exit 2: nothing was measured.
"""
from __future__ import annotations

import argparse
import collections
import hashlib
import pathlib
import re
import sys
import tomllib
from collections.abc import Iterable, Iterator

import python_coverage

ROOT = pathlib.Path(__file__).resolve().parents[2]
LIST = "tools/ci/unrun-lines.toml"
REASONS = ("another system", "root", "network")
# file.go:12.30,14.3 2 0: a block, how many statements it has, how often it ran.
GO_BLOCK = re.compile(r"(?P<file>\S+):(?P<line>\d+)\.(?P<column>\d+),\d+\.\d+ \d+ (?P<ran>\d+)")

# For each measured file, the numbers of its lines that no test ran.
Open = dict[str, set[int]]
WHOLE = 0  # in place of a number: the whole file


def shell_lines(root: pathlib.Path, lcov: pathlib.Path) -> Open:
    """The open lines of an lcov.info, whose paths may be absolute."""
    found: Open = {}
    name = ""
    for row in lcov.read_text(encoding="utf-8").splitlines():
        kind, _, value = row.partition(":")
        if kind == "SF":
            name = str((root / value).resolve().relative_to(root))
            found[name] = set()
        elif kind == "DA":
            line, hits = value.split(",")[:2]
            if hits == "0":
                found[name].add(int(line))
    return found


def python_lines(root: pathlib.Path, out: pathlib.Path) -> Open:
    """The open lines of all our Python, from what python_coverage.py recorded."""
    ran = python_coverage.recorded(out) if out.is_dir() else {}
    if not ran:
        return {}
    return {
        str(path.relative_to(root)): python_coverage.code_lines(path)
        - ran.get(hashlib.sha256(path.read_bytes()).hexdigest(), set())
        for path in python_coverage.product(root)
    }


def has_go_code(path: pathlib.Path) -> bool:
    """Whether a file has functions of the product in it."""
    if path.suffix != ".go" or path.name.endswith("_test.go") or "testdata" in path.parts:
        return False
    return "\nfunc " in path.read_text(encoding="utf-8")


def go_lines(root: pathlib.Path, folder: str, profile: pathlib.Path) -> Open:
    """The first line of each block of a module that no test ran."""
    declared = re.search(r"^module (\S+)", (root / folder / "go.mod").read_text(encoding="utf-8"), re.MULTILINE)
    if declared is None:
        sys.exit(f"unrun lines: {folder}/go.mod names no module")
    counts: collections.Counter[tuple[str, int, int]] = collections.Counter()
    for block in GO_BLOCK.finditer(profile.read_text(encoding="utf-8")):
        name = folder + block["file"].removeprefix(declared[1])
        counts[name, int(block["line"]), int(block["column"])] += int(block["ran"])
    found: Open = {name: set() for name, _, _ in counts}
    for path in python_coverage.tracked(root):
        name = str(path.relative_to(root))
        if found and name.startswith(f"{folder}/") and name not in found and has_go_code(path):
            found[name] = {WHOLE}
    for (name, line, column), ran in counts.items():
        if not ran:
            text = (root / name).read_text(encoding="utf-8").splitlines()
            inside = text[line - 1][column - 1:].strip() in ("", "{")
            found[name].add(line + 1 if inside else line)
    return found


def language(path: pathlib.Path) -> str:
    """Which measurement a listed file belongs to."""
    if path.suffix == ".go":
        return "go"
    return "python" if python_coverage.is_python(path) else "shell"


def entry_faults(entry: dict) -> Iterator[str]:
    """What is wrong with one entry of the list itself."""
    name = entry.get("file") or "an entry that names no file"
    if entry.get("reason") not in REASONS:
        yield f"{name}: the reason must be one of: {', '.join(REASONS)}"
    if not entry.get("why"):
        yield f"{name}: say why no test can run it"
    if not entry.get("lines"):
        yield f"{name}: name its lines"


def differences(root: pathlib.Path, measured: Open, listed: dict[str, collections.Counter[str]]) -> Iterator[str]:
    """Where the lines that no test ran and the list disagree."""
    for name in sorted(measured.keys() | listed.keys()):
        path = root / name
        text = path.read_text(encoding="utf-8").splitlines() if path.is_file() else []
        left = listed.get(name, collections.Counter()).copy()
        for line in sorted(measured.get(name, ())):
            words = "*" if line == WHOLE else text[line - 1].strip()
            if left[words] > 0:
                left[words] -= 1
            else:
                yield f"{name}:{line or 1}: no test runs this line: {words}"
        for words in left.elements():
            yield f"{name}: a test runs this line, or it is gone; take it out of {LIST}: {words}"


def check(root: pathlib.Path, measured: dict[str, Open], module: str = "") -> list[str]:
    """Every fault of the list for the languages, and the Go module, that were measured."""
    entries = tomllib.loads((root / LIST).read_text(encoding="utf-8")).get("unrun", [])
    faults = [fault for entry in entries for fault in entry_faults(entry)]
    listed: dict[str, dict[str, collections.Counter[str]]] = {kind: {} for kind in measured}
    for entry in entries:
        name = entry.get("file", "")
        kind = language(root / name)
        if kind in measured and (kind != "go" or name.startswith(f"{module}/")):
            listed[kind].setdefault(name, collections.Counter()).update(entry.get("lines", []))
    for kind, lines in measured.items():
        faults += differences(root, lines, listed[kind])
    return faults


def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--shell", type=pathlib.Path, metavar="LCOV")
    parser.add_argument("--python", type=pathlib.Path, metavar="OUT")
    parser.add_argument("--go", nargs=2, metavar=("MODULE", "PROFILE"))
    parser.add_argument("--root", type=pathlib.Path, default=ROOT)
    args = parser.parse_args(argv)
    root = args.root.resolve()
    module = args.go[0].strip("/") if args.go else ""
    measured: dict[str, Open] = {}
    if args.shell:
        measured["shell"] = shell_lines(root, args.shell)
    if args.python:
        measured["python"] = python_lines(root, args.python)
    if args.go:
        measured["go"] = go_lines(root, module, pathlib.Path(args.go[1]))
    if not measured or not all(measured.values()):
        print("unrun lines: nothing was measured", file=sys.stderr)
        return 2
    faults = check(root, measured, module)
    for fault in faults:
        print(fault, file=sys.stderr)
    for kind, lines in measured.items():
        print(f"unrun lines: {kind}: {len(lines)} files, {sum(map(len, lines.values()))} lines that no test runs")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())
