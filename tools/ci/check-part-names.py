#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Each part of dot has one word, and all its names are made from it.

ADR-027 has the table. This reads the programs in ~/.local/bin, the folders
of their source, the variables of docs/settings.toml, the folders for state
and cache that the code names, and the spelling in the texts. A name that
does not follow must be in schemas/cli/old-names.toml with the release that
ends it. An entry whose release is here is a fault, and so is one that
nothing uses any more. A name that did change stays on the list with `until`,
the release that no longer reads the old one.

Usage: check-part-names.py [FOLDER]   (FOLDER: the checkout, for tests)
"""

from __future__ import annotations

import json
import re
import sys
import tomllib
from collections.abc import Iterator
from pathlib import Path

CODE = ("lib", "bin", "plugins", "scripts", "defaults")
# Repositories without a command: other parts call them.
CALLED_BY_PARTS = ("policy", "sys")
HOW_IT_IS_MADE = ("tui", "rs", "go", "cli", "helper")
FOLDER = re.compile(r"(?:\.local/state|\.cache|(?:STATE|CACHE)_HOME[^/\s]*)/(dot-[a-z-]+)")
VARIABLE = re.compile(r"(DOTFILES|DOT)_([A-Z0-9]+)")


class Parts:
    """The words of the parts, and whether a name is made from one."""

    def __init__(self, root: Path) -> None:
        domains = json.loads((root / "schemas/cli/domains.json").read_text(encoding="utf-8"))["domains"]
        self.words = frozenset(domain["name"] for domain in domains)

    def fault_of_program(self, name: str) -> str | None:
        """Why `dot-WORD-NOUN` is not a name of a part."""
        word, _, noun = name.removeprefix("dot-").partition("-")
        if word not in self.words and word not in CALLED_BY_PARTS:
            return f'"{word}" is no part'
        made = [part for part in noun.split("-") if part in HOW_IT_IS_MADE]
        return f'"{made[0]}" says how it is made' if made else None

    def fault_of_variable(self, name: str) -> str | None:
        """Why a variable is not where its part has them."""
        found = VARIABLE.match(name)
        if not found:
            return None
        owner, word = found[1], found[2].lower()
        one = word if word in self.words else word.removesuffix("s")
        if one not in self.words or (owner == "DOT" and one == word):
            return None
        return f"it belongs to dot {one}: DOT_{one.upper()}_..."

    def spelled_wrong(self) -> re.Pattern[str]:
        """A part in capitals, or in one word with dot. "The dot CLI" is dot itself."""
        known = sorted(self.words - {"cli"})
        words = "|".join(known)
        capital = "|".join(f"{word.upper()}|{word.capitalize()}" for word in known)
        return re.compile(rf"\b(?:Dot[ -](?i:{words})|dot[ -](?:{capital})|(?:dot|Dot|DOT)(?:AI|UI|MCP))\b")


def programs(root: Path, parts: Parts) -> Iterator[tuple[str, str]]:
    """The programs in ~/.local/bin and the folders of source."""
    local = root / "defaults/dot_local"
    names = [path.name.removeprefix("executable_").split(".")[0] for path in sorted((local / "bin").glob("executable_dot-*"))]
    names += [path.name for path in sorted((local / "share").glob("dot-*")) if path.is_dir()]
    for name in dict.fromkeys(names):
        if fault := parts.fault_of_program(name):
            yield name, fault


def variables(root: Path, parts: Parts) -> Iterator[tuple[str, str]]:
    """Every variable that docs/settings.toml has."""
    settings = tomllib.loads((root / "docs/settings.toml").read_text(encoding="utf-8"))
    names = [name for group in settings["variables"].values() for name in group]
    names += [name for group in settings["internal"].values() for name in group]
    for name in names:
        if fault := parts.fault_of_variable(name):
            yield name, fault


def readable(root: Path, folders: tuple[str, ...], pattern: str = "*") -> Iterator[tuple[str, str]]:
    """The text files below some folders, without what a build made."""
    for folder in folders:
        for path in sorted((root / folder).rglob(pattern)):
            name = path.relative_to(root).as_posix()
            if path.is_symlink() or not path.is_file() or "/target/" in name or "/__pycache__/" in name:
                continue
            try:
                yield name, path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue


def folders_of_state(root: Path) -> Iterator[tuple[str, str]]:
    """Folders for state and cache beside ~/.local/state/dot."""
    found = {match[1] for _, text in readable(root, CODE) for match in FOLDER.finditer(text)}
    for name in sorted(found):
        yield f"state/{name}", f"its folder is dot/{name.removeprefix('dot-')}"


def spellings(root: Path, parts: Parts) -> Iterator[tuple[str, str]]:
    """Texts that write the name of a part in another way."""
    wrong = parts.spelled_wrong()
    for name, text in readable(root, ("docs",), "*.md"):
        for match in wrong.finditer(text):
            yield f"{name}: {match[0]}", "in a text it is dot and the word, in small letters"


def release_of(version: str) -> tuple[int, ...]:
    """A version as numbers, to compare."""
    return tuple(int(number) for number in version.split("."))


def overdue(root: Path, old: dict[str, dict[str, str]]) -> list[str]:
    """Old names whose release is here."""
    data = (root / "defaults/.chezmoidata.toml").read_text(encoding="utf-8")
    now = re.search(r'^dotfiles_version\s*=\s*"([\d.]+)"', data, re.MULTILINE)[1]

    def is_here(entry: dict[str, str], key: str) -> bool:
        return release_of(entry.get(key, "9999")) <= release_of(now)

    faults = [f"{name}: it becomes {entry['new']} in {entry['release']}, and this is {now}" for name, entry in old.items() if is_here(entry, "release")]
    ended = [name for name, entry in old.items() if is_here(entry, "until")]
    return faults + [f"{name}: read until {old[name]['until']}, and this is {now}; take out what reads it, and this entry" for name in ended]


def check(root: Path) -> list[str]:
    """Every fault, and every old name that is gone."""
    parts = Parts(root)
    old = tomllib.loads((root / "schemas/cli/old-names.toml").read_text(encoding="utf-8"))
    found = dict([*programs(root, parts), *variables(root, parts), *folders_of_state(root), *spellings(root, parts)])
    faults = [f"{name}: {why}" for name, why in found.items() if name not in old]
    faults += overdue(root, old)
    return faults + [f"{name}: nothing has this name any more; take it out of old-names.toml" for name, entry in old.items() if name not in found and "until" not in entry]


def main(argv: list[str]) -> int:
    root = Path(argv[0]) if argv else Path(__file__).resolve().parents[2]
    faults = check(root)
    for fault in faults:
        print(f"part names: {fault}", file=sys.stderr)
    if not faults:
        print("part names: each is made from the word of its part, or is on the list of old names")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
