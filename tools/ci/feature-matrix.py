#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Render the dotfiles with the feature flags of defaults/.chezmoidata.toml
moved away from their defaults, and parse what comes out (P1.34 / F60).

  feature-matrix.py               none moved, each flag alone, and all of them
  feature-matrix.py --pairwise    the same, and every pair

Each case renders every file and script of the source with `chezmoi archive`,
which writes to no home. The shell, TOML, JSON and XML files must then parse;
files the flags leave alone are parsed once. A new flag is covered without
editing anything. Only what this system renders is seen: on Linux, no template
branch for macOS.

Exit 0 when every case is right, 1 otherwise.
"""

from __future__ import annotations

import argparse
import hashlib
import itertools
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import xml.etree.ElementTree as ET
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from pathlib import Path, PurePath

ROOT = Path(__file__).resolve().parents[2]
SHELL_NAMES = {".bashrc": "bash", ".bash_profile": "bash", ".profile": "bash", ".zshrc": "zsh",
               ".zshenv": "zsh", ".zprofile": "zsh", ".zlogin": "zsh"}
SHELL_SUFFIXES = {".sh": "bash", ".bash": "bash", ".zsh": "zsh", ".fish": "fish"}
INTERPRETERS = {"sh": "bash", "bash": "bash", "dash": "bash", "zsh": "zsh", "fish": "fish"}
Case = tuple[str, dict[str, bool]]


def load_boolean_flags(data_file: Path) -> dict[str, bool]:
    data = tomllib.loads(data_file.read_text(encoding="utf-8"))
    features = data.get("features") or {}
    return {k: v for k, v in sorted(features.items()) if isinstance(v, bool)}


def cases(flags: dict[str, bool], pairwise: bool) -> list[Case]:
    names = list(flags)
    moved = [(), *((n,) for n in names)]
    if pairwise:
        moved += itertools.combinations(names, 2)
    found = [(",".join(f"{n}={str(not flags[n]).lower()}" for n in group) or "defaults",
              {n: not flags[n] for n in group}) for group in moved]
    return [*found, ("every flag moved", {n: not flags[n] for n in names})]


# -- render --------------------------------------------------------------------
def offline_source(repo: Path, into: Path) -> Path:
    """A copy of defaults/ without .chezmoiexternal*, which each case would
    download, beside links to the rest, from which scripts include files.
    A copy, because chezmoi does not look into a folder that is a link."""
    into.mkdir()
    for entry in repo.iterdir():
        if entry.name not in (".git", "defaults"):
            (into / entry.name).symlink_to(entry)
    return Path(shutil.copytree(repo / "defaults", into / "defaults", symlinks=True,
                                ignore=shutil.ignore_patterns(".chezmoiexternal*")))


def render(source: Path, overrides: dict[str, bool], home: Path) -> bytes:
    """A tar of every file and script; raises with chezmoi's own message."""
    config = home / "chezmoi.toml"
    config.write_text("", encoding="utf-8")
    env = {**os.environ, "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"),
           "XDG_CACHE_HOME": str(home / ".cache"), "XDG_DATA_HOME": str(home / ".local/share"),
           "XDG_STATE_HOME": str(home / ".local/state")}
    proc = subprocess.run(
        ["chezmoi", "archive", "--exclude=externals", "--config", str(config), "--source", str(source),
         "--working-tree", str(source.parent), "--destination", str(home), "--override-data", json.dumps({"features": overrides})],
        env=env, stdin=subprocess.DEVNULL, capture_output=True, check=False)
    if proc.returncode != 0:
        raise ValueError(proc.stderr.decode("utf-8", "replace").strip())
    return proc.stdout


# -- parse ---------------------------------------------------------------------
def shell_parser(shell: str) -> Callable[[bytes], object] | None:
    path = shutil.which(shell)
    if path is None:
        return None

    def parse(text: bytes) -> None:
        # From a file: fish reads no script from stdin with -n.
        with tempfile.NamedTemporaryFile() as script:
            script.write(text)
            script.flush()
            proc = subprocess.run([path, "-n", script.name], capture_output=True, check=False)
        if proc.returncode != 0:
            raise ValueError(proc.stderr.decode("utf-8", "replace").replace(script.name, shell).strip())

    return parse


def parse_json(text: bytes) -> None:
    """JSON, with the comment lines VS Code reads."""
    json.loads(re.sub(rb"(?m)^\s*//.*$", b"", text))


def parsers() -> dict[str, Callable[[bytes], object] | None]:
    return {"bash": shell_parser("bash"), "zsh": shell_parser("zsh"), "fish": shell_parser("fish"),
            "toml": lambda text: tomllib.loads(text.decode("utf-8")), "json": parse_json, "xml": ET.fromstring}


def kind_of(name: str, text: bytes) -> str | None:
    path = PurePath(name)
    if path.suffix in (".toml", ".json"):
        return path.suffix[1:]
    if path.suffix in (".plist", ".xml") or path.name == "fonts.conf":
        return "xml"
    first = text.split(b"\n", 1)[0].decode("utf-8", "replace")
    if first.startswith("#!"):
        program = first.split()[1 if "/env " in first else 0].rpartition("/")[2]
        return INTERPRETERS.get(program)
    return SHELL_NAMES.get(path.name) or SHELL_SUFFIXES.get(path.suffix)


class Checker:
    """Parses each distinct file once, however many cases render it."""

    def __init__(self) -> None:
        self.parsers = parsers()
        self.known: dict[tuple[str, str], str | None] = {}

    def problem(self, name: str, text: bytes) -> str | None:
        kind = kind_of(name, text)
        parse = self.parsers.get(kind) if kind else None
        if parse is None:
            return None
        key = (kind, hashlib.sha256(text).hexdigest())
        if key not in self.known:
            try:
                parse(text)
                self.known[key] = None
            except (ValueError, ET.ParseError) as err:  # each parser's error is one of these
                self.known[key] = str(err)
        return self.known[key]

    def problems(self, archive: bytes) -> list[str]:
        found = []
        with tarfile.open(fileobj=BytesIO(archive)) as tar:
            for member in filter(tarfile.TarInfo.isfile, tar):
                problem = self.problem(member.name, tar.extractfile(member).read())
                if problem:
                    found.append(f"{member.name}: {problem}")
        return found


def check_case(source: Path, checker: Checker, case: Case) -> list[str]:
    label, overrides = case
    with tempfile.TemporaryDirectory(prefix="feature-matrix.") as home:
        try:
            return [f"FAIL {label}: {p}" for p in checker.problems(render(source, overrides, Path(home)))]
        except ValueError as err:
            return [f"FAIL {label}: {err}"]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--pairwise", action="store_true")
    parser.add_argument("--strict", action="store_true", help="fail when a shell to parse with is missing")
    parser.add_argument("--list", action="store_true", help="print planned cases and exit")
    args = parser.parse_args(argv)
    repo = args.repo.resolve()
    planned = cases(load_boolean_flags(repo / "defaults/.chezmoidata.toml"), args.pairwise)
    if args.list:
        print("\n".join(label for label, _ in planned))
        return 0
    checker = Checker()
    with tempfile.TemporaryDirectory(prefix="feature-matrix.") as tmp, ThreadPoolExecutor(max_workers=4) as pool:
        source = offline_source(repo, Path(tmp) / "source")
        results = [check_case(source, checker, planned[0])]  # parses what the flags leave alone
        results += pool.map(lambda case: check_case(source, checker, case), planned[1:])
    for line in itertools.chain.from_iterable(results):
        print(line, file=sys.stderr)
    skipped = [name for name, parse in checker.parsers.items() if parse is None]
    if skipped:
        print(f"feature-matrix: not installed, so their files were not parsed: {', '.join(skipped)}", file=sys.stderr)
    failed = sum(map(bool, results))
    print(f"feature-matrix: {len(planned) - failed}/{len(planned)} case(s) passed, "
          f"{len(checker.known)} distinct files parsed")
    return 1 if failed or (skipped and args.strict) else 0


if __name__ == "__main__":
    sys.exit(main())
