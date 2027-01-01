#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The commands that messages name and that are not there.

    named_commands.py ROOT

A message names a command as 'dot config apply' or as Usage: dot config apply.
Each such name has to start with a command, a group of them or a shortcut of
lib/dot/data/commands.txt. A name that is gone does not count: who follows the
message would only be told another name. 'dot sandbox: …' only says who
speaks. Prints FILE:LINE: NAME for each.
"""

import pathlib
import re
import sys

NAMED = re.compile(r"(?:'|Usage: )dot ([a-z][a-z-]*(?: [a-z][a-z-]*)?)(?![a-z:-])")
PLACES = ("lib/dot", "plugins", "scripts", "defaults/dot_local/bin")
OWN = {"help", "version", "completions"}  # of bin/dot itself


def known(root):
    """Each command and each way to start one, and the groups with words of their own."""
    starts, takes_words = set(OWN), set(OWN)
    for line in (root / "lib/dot/data/commands.txt").read_text(encoding="utf-8").splitlines():
        kind, name, *rest = [*line.split("|"), "", ""]
        if kind == "cmd":
            words = name.split()
            starts |= {" ".join(words[:count]) for count in range(1, len(words) + 1)}
            if len(words) == 1:
                takes_words.add(name)
        elif kind == "alias" and rest[0] == "shortcut":
            starts.add(name)
            takes_words.add(name)
        elif kind == "dom":
            starts.add(name)
        elif kind == "ent":
            starts |= {f"{name} {word}" for word in rest[0].split()}
    return starts, takes_words


def main():
    root = pathlib.Path(sys.argv[1])
    starts, takes_words = known(root)
    for place in PLACES:
        for path in sorted((root / place).rglob("*")):
            if not path.is_file() or path.suffix in (".tsv", ".txt", ".wasm"):
                continue
            for number, line in enumerate(path.read_text(encoding="utf-8", errors="ignore").splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                for name in NAMED.findall(line):
                    if name not in starts and name.split()[0] not in takes_words:
                        print(f"{path.relative_to(root)}:{number}: {name}")


if __name__ == "__main__":
    main()
