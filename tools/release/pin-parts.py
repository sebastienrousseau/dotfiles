#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Which file of each part with a repository of its own does `dot` install (P2.11)?

lib/dot/parts.sha256 names one archive for each such part, with its SHA-256, and
`dot cli install <part>` installs that file and no other.

  pin-parts.py                          is the list right? One line for a part, at
                                        a version that is not newer than the
                                        dotfiles, and a line for every part that
                                        plugins/ does not hold. Without a network
  pin-parts.py --release                the same, and exactly at this version
  pin-parts.py --version X.Y.Z PART...  write the line of each PART, and of those
                                        listed already, from the releases X.Y.Z,
                                        also from drafts. An archive must be in the
                                        SHA256SUMS of its release, and GitHub must
                                        attest that reusable-part-release.yml made
                                        it from the tag. Needs gh, signed in

Exits 0 when all is well, 1 when it is not, 2 on bad usage.
"""

from __future__ import annotations

import argparse
import importlib.util
import re
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

_SPEC = importlib.util.spec_from_file_location("pin_programs", Path(__file__).with_name("pin-programs.py"))
programs = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(programs)

LIST = "lib/dot/parts.sha256"
SIGNER = f"{programs.OWNER}/dotfiles/.github/workflows/reusable-part-release.yml"
LINE = re.compile(
    rf"[0-9a-f]{{64}}  https://github\.com/{programs.OWNER}/dot-(?P<part>[a-z]+)/releases/download/"
    r"v(?P<version>\d+\.\d+\.\d+)/dot-(?P=part)-(?P=version)\.tar\.gz"
)


def every_part(root: Path) -> list[str]:
    """The parts of dot, whatever this tree holds: the groups name them all."""
    groups = (root / "lib/dot/data/groups.txt").read_text(encoding="utf-8").splitlines()
    return sorted(part for line in groups if line.startswith("grp|") for part in line.split("|")[3].split())


def faults(lines: list[str], root: Path, ours: str, exact: bool) -> list[str]:
    """What is wrong with the list, for the tree ROOT at version OURS."""
    known, listed, out = every_part(root), [], []
    for line in lines:
        match = LINE.fullmatch(line)
        if not match or match["part"] not in known:
            out.append(f"not the file of a part: {line}")
            continue
        listed.append(match["part"])
        version = match["version"]
        if version != ours if exact else programs.numbers(version) > programs.numbers(ours):
            out.append(f"{match['part']}: {version} is not {'' if exact else 'at or before '}{ours}")
    out += [f"{part} is there twice" for part in sorted(set(listed)) if listed.count(part) > 1]
    out += [f"{part} is neither in plugins/ nor in the list" for part in known
            if part not in listed and not (root / "plugins" / part / "dot-plugin.toml").is_file()]
    return out


def write(root: Path, version: str, parts: list[str]) -> None:
    """The list again, with PARTS in it, all of it or nothing."""
    found = (LINE.fullmatch(line) for line in programs.pins((root / LIST).read_text(encoding="utf-8")))
    lines = []
    for part in sorted({*parts, *(match["part"] for match in found if match)}):
        with tempfile.TemporaryDirectory(prefix="pin-") as folder:
            lines += programs.pin(f"dot-{part}", version, Path(folder), [f"dot-{part}-{version}.tar.gz"],
                                  "--signer-workflow", SIGNER)
    programs.save(root / LIST, lines)


def parse(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    what = parser.add_mutually_exclusive_group()
    what.add_argument("--release", action="store_true", help="each one exactly at the version of the dotfiles")
    what.add_argument("--version", help="write the list from the releases of this version")
    parser.add_argument("--root", type=Path, default=programs.ROOT, help=argparse.SUPPRESS)
    parser.add_argument("parts", nargs="*", metavar="PART")
    args = parser.parse_args(argv)
    if args.version is None and args.parts:
        parser.error("a PART goes with --version")
    if args.version is not None and not programs.VERSION.fullmatch(args.version):
        parser.error("--version takes X.Y.Z")
    strange = [part for part in args.parts if part not in every_part(args.root)]
    if strange:
        parser.error(f"not a part of dot: {', '.join(strange)}")
    return args


def main(argv: list[str] | None = None) -> int:
    args = parse(argv)
    if args.version is not None:
        try:
            write(args.root, args.version, args.parts)
        except (OSError, ValueError, subprocess.CalledProcessError) as err:
            print(f"pin-parts: nothing was written: {err}", file=sys.stderr)
            return 1
    ours = tomllib.loads((args.root / "defaults/.chezmoidata.toml").read_text(encoding="utf-8"))["dotfiles_version"]
    lines = programs.pins((args.root / LIST).read_text(encoding="utf-8"))
    wrong = faults(lines, args.root, ours, args.release)
    for fault in wrong:
        print(f"pin-parts: {fault}", file=sys.stderr)
    if not wrong:
        print(f"pin-parts: {len(lines)} parts have a repository of their own" if lines else "pin-parts: every part comes with dot")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
