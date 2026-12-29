#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What tools/ci/drill-upgrade.sh compares, before and after an update.

    upgrade-state.py snapshot <PATHS >FILE       the state of each path
    upgrade-state.py same BEFORE AFTER           fails, naming what differs
    upgrade-state.py restored BEFORE MANIFEST [EXCEPT...]
                                                 fails when a path that the apply
                                                 saved is not as it was before
    upgrade-state.py doctor BEFORE AFTER         fails on a warning or a failure
                                                 that `dot doctor --json` did not
                                                 have before

A state is `mode:sha256` of a file, `link:target`, `dir` or `absent`.
"""

import hashlib
import json
import os
import stat
import sys
from pathlib import Path


def state(path: str) -> str:
    """One path as a word that changes when the path does."""
    try:
        info = os.lstat(path)
    except OSError:
        return "absent"
    if stat.S_ISLNK(info.st_mode):
        return f"link:{os.readlink(path)}"
    if stat.S_ISDIR(info.st_mode):
        return "dir"
    return f"{stat.S_IMODE(info.st_mode):o}:{hashlib.sha256(Path(path).read_bytes()).hexdigest()}"


def read(file: str) -> dict[str, str]:
    """A snapshot, as path to state."""
    rows = (line.split("\t", 1) for line in Path(file).read_text().splitlines())
    return {path: seen for seen, path in rows}


def report(what: str, found: list[str]) -> int:
    for line in found:
        print(f"  {what}: {line}")
    return 1 if found else 0


def snapshot() -> int:
    for path in sorted(line.rstrip("\n") for line in sys.stdin):
        print(f"{state(path)}\t{path}")
    return 0


def same(before: str, after: str) -> int:
    old, new = read(before), read(after)
    paths = sorted(old.keys() | new.keys())
    return report("changed", [p for p in paths if old.get(p) != new.get(p)])


def restored(before: str, manifest: str, *kept: str) -> int:
    """The manifest of dot's own backup says which paths the apply touched;
    what they were like comes from the snapshot the drill took itself."""
    old, home, wrong = read(before), os.environ["HOME"], []
    for line in Path(manifest).read_text().splitlines():
        kind, mode, digest, name = line.split("\t", 3)
        path = f"{home}/{name}"
        now = state(path)
        if kind in ("dir", "link") and path not in old or path in kept:
            continue
        # A file that no release managed until now is not in the snapshot.
        was = "absent" if kind == "absent" else old.get(path, f"{mode}:{digest}")
        # A folder the apply made stays when something else put a file in it.
        if now != was and not (was == "absent" and now == "dir"):
            wrong.append(f"{path} (was {was}, is {now})")
    return report("not put back", wrong)


def doctor(before: str, after: str) -> int:
    def findings(file: str) -> dict[tuple[str, str], str]:
        rows = json.loads(Path(file).read_text())["results"]
        return {(r["status"], r["check"]): r["message"] for r in rows if r["status"] != "pass"}

    old, new = findings(before), findings(after)
    return report("new since the update", [f"{k[0]} {k[1]}: {m}" for k, m in new.items() if k not in old])


COMMANDS = {"snapshot": snapshot, "same": same, "restored": restored, "doctor": doctor}


def main(argv: list[str]) -> int:
    if not argv or argv[0] not in COMMANDS:
        print(__doc__, file=sys.stderr)
        return 2
    return COMMANDS[argv[0]](*argv[1:])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
