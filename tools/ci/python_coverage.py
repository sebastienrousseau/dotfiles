#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Measure which lines of our Python the tests run, without a package.

    tools/ci/python_coverage.py install OUT [--site DIR]  # every python3 from here on
    tools/ci/python_coverage.py report OUT [--min PCT]    # exit 1 below PCT

`install` puts python_line_tracer.py into the interpreter's own folder for
packages, so it is for a throwaway machine. `report` counts the tracked Python
outside tests/, scripts without .py included.
"""
from __future__ import annotations

import argparse
import collections
import hashlib
import pathlib
import site
import subprocess
import sys
import types

ROOT = pathlib.Path(__file__).resolve().parents[2]
TRACER = pathlib.Path(__file__).with_name("python_line_tracer.py")


def install(out: pathlib.Path, folder: pathlib.Path) -> None:
    """Copy the tracer into folder, with the folder it writes to."""
    out.mkdir(parents=True, exist_ok=True)
    folder.mkdir(parents=True, exist_ok=True)
    text = TRACER.read_text(encoding="utf-8")
    if text.count('\nOUT = ""\n') != 1:
        sys.exit(f"python_coverage: {TRACER.name} has no single empty OUT")
    text = text.replace('\nOUT = ""\n', f"\nOUT = {str(out.resolve())!r}\n")
    (folder / "dot_line_tracer.py").write_text(text, encoding="utf-8")
    (folder / "dot_line_tracer.pth").write_text("import dot_line_tracer\n", encoding="utf-8")


def code_lines(path: pathlib.Path) -> set[int]:
    """The lines of a file that Python runs.

    From 3.14 on, annotations are code of their own (PEP 649) that runs only
    when a program asks for them, so their lines would stay open for good.
    The file is compiled without the __future__ imports of this one.
    """
    pending: list[types.CodeType] = [compile(path.read_bytes(), str(path), "exec", dont_inherit=True)]
    lines: set[int] = set()
    while pending:
        code = pending.pop()
        lines |= {line for _, _, line in code.co_lines() if line}
        parts = [part for part in code.co_consts if isinstance(part, types.CodeType)]
        pending += [part for part in parts if part.co_name != "__annotate__"]
    return lines


def is_python(path: pathlib.Path) -> bool:
    """Whether a tracked file is Python: by its name, or by its first line."""
    if path.is_symlink() or not path.is_file():
        return False
    if path.suffix:
        return path.suffix == ".py"
    with path.open("rb") as text:
        first = text.readline(200)
    return first.startswith(b"#!") and b"python" in first


def tracked(root: pathlib.Path) -> list[pathlib.Path]:
    """What git tracks, without the tests."""
    names = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True).stdout
    return [root / name for name in names.decode().split("\0") if name and not name.startswith("tests/")]


def product(root: pathlib.Path) -> list[pathlib.Path]:
    """Our Python."""
    return [path for path in tracked(root) if is_python(path)]


def recorded(out: pathlib.Path) -> dict[str, set[int]]:
    """The lines that ran, by the digest of the file."""
    ran: dict[str, set[int]] = collections.defaultdict(set)
    for record in out.iterdir():
        for row in record.read_text(encoding="utf-8").splitlines():
            digest, line = row.split("\t")
            ran[digest].add(int(line))
    return ran


def report(root: pathlib.Path, out: pathlib.Path, least: float) -> int:
    """Print the figure and the files with the most lines that never ran."""
    ran = recorded(out) if out.is_dir() else {}
    if not ran:
        print(f"python coverage: nothing was recorded in {out}", file=sys.stderr)
        return 1
    rows = []
    for path in product(root):
        lines = code_lines(path)
        missed = lines - ran.get(hashlib.sha256(path.read_bytes()).hexdigest(), set())
        rows.append((len(missed), len(lines), str(path.relative_to(root))))
    total = sum(count for _, count, _ in rows)
    hit = total - sum(open_lines for open_lines, _, _ in rows)
    share = 100 * hit / total if total else 0.0
    print(f"python coverage: {hit}/{total} = {share:.2f}% of {len(rows)} files (floor {least:g}%)")
    for open_lines, count, name in sorted(rows, reverse=True)[:15]:
        print(f"  {open_lines:>4} of {count:>4} lines never ran  {name}")
    return 0 if share >= least else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("action", choices=("install", "report"))
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--site", type=pathlib.Path, default=pathlib.Path(site.getsitepackages()[0]))
    parser.add_argument("--min", type=float, default=0.0)
    parser.add_argument("--root", type=pathlib.Path, default=ROOT)
    args = parser.parse_args()
    if args.action == "install":
        install(args.out, args.site)
        return 0
    return report(args.root.resolve(), args.out, args.min)


if __name__ == "__main__":
    sys.exit(main())
