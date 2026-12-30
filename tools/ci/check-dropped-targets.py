#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check that a file a release stops installing does not stay behind for ever.

chezmoi forgets a file that leaves defaults/: every home that got it keeps it,
and a command or a file that a shell loads goes on acting. ~/.local/bin/ip,
dropped in 0.2.483, still hid the system's `ip` a hundred releases later.

tools/ci/shipped-targets.txt has a line for everything we ever installed in a
home. Each must still be installed, or be removed (by defaults/.chezmoiremove,
a remove_ entry, or defaults/.chezmoitemplates/dropped-files), or have the
reason why it stays, after a tab.

    tools/ci/check-dropped-targets.py            # check
    tools/ci/check-dropped-targets.py --update   # add this release's new targets
"""

from __future__ import annotations

import argparse
import re
import sys
from fnmatch import fnmatchcase
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
ATTRIBUTE = re.compile(
    r"(private|exact|readonly|empty|executable|create|modify|symlink|encrypted)_"
)
HEX = re.compile(r"[0-9a-f]{64}")


def target_name(part: str, is_file: bool) -> str:
    """What chezmoi calls one component of a source path in the home."""
    while match := ATTRIBUTE.match(part):
        part = part[match.end() :]
    if part.startswith("dot_"):
        part = "." + part[len("dot_") :]
    elif part.startswith("literal_"):
        part = part[len("literal_") :]
    return part.removesuffix(".tmpl") if is_file else part


def source_targets(source: Path) -> tuple[set[str], set[str]]:
    """The targets that SOURCE installs, and the ones that it removes: by a
    remove_ entry, or, as "folder/", whatever else an exact_ folder holds."""
    installed: set[str] = set()
    removed: set[str] = set()
    for path in sorted(p for p in source.rglob("*") if p.is_file()):
        parts = path.relative_to(source).parts
        if any(p.startswith((".", "run_", "__pycache__")) for p in parts):
            continue
        names = [target_name(p, i == len(parts) - 1) for i, p in enumerate(parts)]
        for i, part in enumerate(parts[:-1]):
            if re.match(r"([a-z]+_)*exact_", part):
                removed.add("/".join(names[: i + 1]) + "/")
        if parts[-1].startswith("remove_"):
            names[-1] = target_name(parts[-1].removeprefix("remove_"), True)
            removed.add("/".join(names))
        else:
            installed.add("/".join(names))
    return installed, removed


def removal_lines(source: Path) -> tuple[set[str], list[str]]:
    """The targets that .chezmoiremove and dropped-files name, and what is
    wrong with their lines."""
    named: set[str] = set()
    problems: list[str] = []
    for line in (source / ".chezmoiremove").read_text(encoding="utf-8").splitlines():
        if line and not line.startswith(("#", "{{")):
            named.add(line)
    dropped = source / ".chezmoitemplates" / "dropped-files"
    for line in dropped.read_text(encoding="utf-8").splitlines():
        if line.startswith("#"):
            continue
        target, *hashes = line.split(" ")
        named.add(target)
        if not hashes or not all(HEX.fullmatch(h) for h in hashes):
            problems.append(f"dropped-files: {target}: needs the SHA-256 of what we shipped")
    return named, problems


def is_removed(target: str, removed: set[str]) -> bool:
    """Whether REMOVED has TARGET, a pattern for it, or a folder that it is in."""
    folders = [target]
    while "/" in folders[-1]:
        folders.append(folders[-1].rsplit("/", 1)[0])
    return any(f in removed or f + "/" in removed for f in folders) or any(
        # As for chezmoi, `*` stops at a folder.
        fnmatchcase(target, pattern) and target.count("/") == pattern.count("/")
        for pattern in removed
    )


def check(source: Path, listed: dict[str, str]) -> list[str]:
    """What is wrong, one message each."""
    installed, removed = source_targets(source)
    named, problems = removal_lines(source)
    removed |= named
    for target in sorted(installed - set(listed)):
        problems.append(f"{target}: new; add it with --update, so that dropping it later is seen")
    for target in sorted(named & installed):
        problems.append(f"{target}: is installed and removed at once")
    for target, reason in sorted(listed.items()):
        if target in installed:
            if reason:
                problems.append(f"{target}: is installed, so it needs no reason ({reason})")
        elif not reason and not is_removed(target, removed):
            problems.append(
                f"{target}: is not installed any more, and stays in every home that has it. "
                "Name it in defaults/.chezmoitemplates/dropped-files with the SHA-256 of each "
                "version we shipped, or give the reason why it stays in tools/ci/shipped-targets.txt"
            )
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=REPO_ROOT)
    parser.add_argument("--update", action="store_true", help="add this release's new targets")
    args = parser.parse_args()
    path = args.root / "tools" / "ci" / "shipped-targets.txt"
    lines = path.read_text(encoding="utf-8").splitlines()
    header = [line for line in lines if line.startswith("#")]
    listed = {
        target: reason
        for target, _, reason in (ln.partition("\t") for ln in lines if ln and ln not in header)
    }
    source = args.root / "defaults"
    if args.update:
        for target in source_targets(source)[0] - set(listed):
            listed[target] = ""
        rows = [f"{t}\t{r}" if r else t for t, r in sorted(listed.items())]
        path.write_text("\n".join(header + rows) + "\n", encoding="utf-8")
    problems = check(source, listed)
    for problem in problems:
        print(f"dropped targets: {problem}", file=sys.stderr)
    if not problems:
        print(f"dropped targets: {len(listed)} ever installed, each accounted for")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
