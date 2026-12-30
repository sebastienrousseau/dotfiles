#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Which shell files each nightly job of planted faults looks at.

    tools/ci/mutation-schedule.py AREA     # the files of one job, a line each
    tools/ci/mutation-schedule.py --areas  # the areas, as JSON for a matrix
    tools/ci/mutation-schedule.py --check  # fails for a file that no job has

The scripts of mutation-core.txt have a job of their own, and each plugin has
one. Every other shell file belongs to the first area whose folder holds it.
"""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from mutation_select import is_shell_file

AREAS = {
    "dispatcher": ("bin/", "lib/"),
    "scripts": ("scripts/",),
    "deployed": ("defaults/", "registry/"),
    "setup": ("install/", "install.sh", "pkg/"),
    "tools": ("tools/",),
}
# Nobody's machine runs these, or a fault in them is seen at once.
OUTSIDE = {
    "plugins/": "a job for each plugin",
    "tests/": "the tests themselves",
    "examples/": "shown to a reader; CI runs each one whole",
    "benches/": "they measure, and a wrong one fails its own budget",
    "fuzz/": "started by OSS-Fuzz only",
    ".clusterfuzzlite/": "started by ClusterFuzzLite only",
    ".devcontainer/": "CI builds the container",
}


def shell_files(root: Path) -> list[str]:
    """Every tracked shell file that is not one of the core scripts."""
    listed = (root / "tools/ci/mutation-core.txt").read_text(encoding="utf-8")
    core = {line.strip() for line in listed.splitlines()}
    out = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True, text=True, check=True)
    found = [f for f in out.stdout.split("\0") if f and f not in core]
    return [f for f in found if (p := root / f).is_file() and not p.is_symlink() and is_shell_file(p)]


def area_of(file: str) -> str | None:
    """The area of FILE; None when no job has it and nothing says why."""
    if file.startswith(tuple(OUTSIDE)):
        return "outside"
    return next((name for name, folders in AREAS.items() if file.startswith(folders)), None)


def check(files: list[str]) -> int:
    lost = [f for f in files if area_of(f) is None]
    for file in lost:
        print(f"mutation-schedule: no nightly job plants faults in {file}; add its folder to AREAS", file=sys.stderr)
    return 1 if lost else 0


def main(argv: list[str]) -> int:
    root = Path(__file__).resolve().parents[2]
    match argv:
        case ["--areas"]:
            print(json.dumps(list(AREAS)))
        case ["--check"]:
            return check(shell_files(root))
        case [area] if area in AREAS:
            print("\n".join(f for f in shell_files(root) if area_of(f) == area))
        case _:
            print(__doc__, file=sys.stderr)
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
