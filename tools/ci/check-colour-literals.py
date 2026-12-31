#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""No settings file and no program has a colour of its own.

A colour comes from the theme (`$t.term.c1`, palette.env), from the 16 of the
terminal, which a theme sets, or from lib/dot/colour/colours.toml. This finds
the others in tmux, the shells, the editors, dot ai and the scripts:

  #rrggbb                      a colour by its value
  38;5;N, colourN, N over 15   one of the 240 that no theme sets
  38;2;R;G;B                   the same by its parts
  a colour on a colour         such as 37;41: a theme makes its colours to be
                               read on its background, not on each other

Usage: check-colour-literals.py [FOLDER]   (FOLDER: the checkout, for tests)
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOTS = ("defaults", "lib", "bin", "plugins", "scripts")
# Files whose colours are the point of them, each with the reason.
ALLOWED = {
    "lib/dot/colour/": "the one source",
    "defaults/.theme-manifest/": "the themes",
    "defaults/.chezmoidata/apple.toml": "made by `make colours`",
    "defaults/dot_local/share/dot-ui/src/colours/": "made by `make colours`",
    "defaults/dot_local/share/dot-ai-tui/src/colours/": "made by `make colours`",
    "plugins/theme/libexec/": "the theme part makes themes, and names KDE's accents",
    "defaults/Code/": "documents, with examples",
    "scripts/theme/install-tray-icons.sh": "white in icons, which the desktop colours",
    "defaults/dot_config/dms/settings.json": "black shadows, and white where no colour is chosen",
    "defaults/dot_config/tmux/tmux.conf.tmpl": "black and white, where the data has no frame",
}
SKIPPED = {".svg", ".png", ".heic", ".jpg", ".md", ".lock", ".json5"}
HIGH = r"(?:1[6-9]|[2-9]\d|[12]\d\d)"
KINDS = (
    ("a colour by its value", re.compile(r"(?<![&\w])#[0-9a-fA-F]{6}(?![0-9a-fA-F\w])")),
    ("a colour that no theme sets", re.compile(rf"[34]8;5;{HIGH}(?!\d)|\bcolou?r{HIGH}(?!\d|\s*[=:])|[34]8;2;\d+;\d+;\d+")),
    ("a colour on a colour", re.compile(r"\[(?:\d+;)*3[0-7];4[0-7]m|\[(?:\d+;)*4[0-7];3[0-7]m")),
    ("a colour on a colour", re.compile(r"^set \w+color (?:bold,)?[a-z]+,[a-z]+$")),
)
COMMENT = re.compile(r"^\s*(?:#(?![0-9a-fA-F]{6}\b)|//|--|;)")


def lines_of(path: Path) -> list[str]:
    """The lines of a text; none of a picture, and none of a Rust file's tests."""
    if path.suffix in SKIPPED or "tests" in path.parts or path.name in {"tests.rs", "test.rs"}:
        return []
    try:
        text = path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        return []
    return (text.split("#[cfg(test)]")[0] if path.suffix == ".rs" else text).splitlines()


def found_in(name: str, path: Path) -> list[str]:
    """Each colour of its own that a file has."""
    return [
        f"{name}:{number}: {match.group(0)} is {kind}"
        for number, line in enumerate(lines_of(path), 1)
        if not COMMENT.match(line)
        for kind, pattern in KINDS
        for match in pattern.finditer(line)
    ]


def main(argv: list[str]) -> int:
    root = Path(argv[0]) if argv else Path(__file__).resolve().parents[2]
    found = []
    for path in sorted(p for folder in ROOTS for p in (root / folder).rglob("*") if p.is_file()):
        name = path.relative_to(root).as_posix()
        if not name.startswith(tuple(ALLOWED)) and "/target/" not in name:
            found += found_in(name, path)
    print("\n".join(found) if found else "colour literals: none outside the theme and lib/dot/colour")
    if found:
        print("Take it from the theme, the terminal's 16, or lib/dot/colour/colours.toml.")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
