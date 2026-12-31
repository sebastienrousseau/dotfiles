#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Which file of each program does this release of the dotfiles install (P2.11)?

dot-ai, dot-ui, dot-mcp and dot-policy have repositories of their own.
lib/dot/programs.sha256 names one archive of each for each system, with its
SHA-256, and an apply installs that file and no other.

  pin-programs.py                  is the list whole? No program, or all four for
                                   all four systems, at one version that is not
                                   newer than the dotfiles. Without a network
  pin-programs.py --release        the same, and exactly at this version
  pin-programs.py --version X.Y.Z  write the list from the releases X.Y.Z, also
                                   from drafts. Each archive must be in the
                                   SHA256SUMS of its release, and GitHub must
                                   attest that the tag X.Y.Z of its repository made
                                   it. Needs gh, signed in

Exits 0 when all is well, 1 when it is not, 2 on bad usage.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

OWNER = "sebastienrousseau"
PROGRAMS = ("dot-ai", "dot-mcp", "dot-policy", "dot-ui")
SYSTEMS = ("darwin-amd64", "darwin-arm64", "linux-amd64", "linux-arm64")
ROOT = Path(__file__).resolve().parents[2]
LIST = "lib/dot/programs.sha256"
VERSION = re.compile(r"\d+\.\d+\.\d+")
LINE = re.compile(
    rf"([0-9a-f]{{64}})  https://github\.com/{OWNER}/(?P<repo>[a-z-]+)/releases/download/v(?P<tag>[\d.]+)/"
    r"(?P<program>[a-z-]+?)-(?P<version>\d+\.\d+\.\d+)-(?P<system>[a-z]+-[a-z0-9]+)\.tar\.gz"
)


def numbers(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


def pins(text: str) -> list[str]:
    return [line for line in text.splitlines() if line and not line.startswith("#")]


def faults(lines: list[str], ours: str, exact: bool) -> list[str]:
    """What is wrong with the list, for the dotfiles at version OURS."""
    if not lines:
        return ["no program is pinned"] if exact else []
    found, versions, out = [], set(), []
    for line in lines:
        match = LINE.fullmatch(line)
        if not match or match["repo"] != match["program"] or match["tag"] != match["version"]:
            out.append(f"not a file of a release: {line}")
            continue
        found.append((match["program"], match["system"]))
        versions.add(match["version"])
    wanted = [(program, system) for program in PROGRAMS for system in SYSTEMS]
    out += [f"{program} for {system} is missing" for program, system in wanted if (program, system) not in found]
    out += [f"{program} for {system} is not one of ours, or is there twice"
            for program, system in found if (program, system) not in wanted or found.count((program, system)) > 1]
    if len(versions) > 1:
        out.append(f"more than one version: {', '.join(sorted(versions, key=numbers))}")
    out += [f"{version} is not {'' if exact else 'at or before '}{ours}" for version in sorted(versions, key=numbers)
            if (version != ours if exact else numbers(version) > numbers(ours))]
    return out


def gh(*words: str) -> None:
    subprocess.run(["gh", *words], check=True, stdout=subprocess.DEVNULL)


def pin(program: str, version: str, folder: Path) -> list[str]:
    """The lines of PROGRAM, whose files are downloaded to FOLDER and checked."""
    repo = f"{OWNER}/{program}"
    gh("release", "download", f"v{version}", "--repo", repo, "--dir", str(folder),
       "--pattern", "SHA256SUMS", *(word for system in SYSTEMS for word in ("--pattern", f"{program}-{version}-{system}.tar.gz")))
    listed = {line[66:].strip(): line[:64] for line in (folder / "SHA256SUMS").read_text(encoding="utf-8").splitlines()}
    lines = []
    for system in SYSTEMS:
        name = f"{program}-{version}-{system}.tar.gz"
        digest = hashlib.sha256((folder / name).read_bytes()).hexdigest()
        if listed.get(name) != digest:
            raise ValueError(f"{name} is not the file that SHA256SUMS names")
        gh("attestation", "verify", str(folder / name), "--repo", repo, "--source-ref", f"refs/tags/v{version}")
        lines.append(f"{digest}  https://github.com/{repo}/releases/download/v{version}/{name}")
    return lines


def write(path: Path, version: str) -> None:
    """The list again, all of it or nothing."""
    lines = []
    for program in PROGRAMS:
        with tempfile.TemporaryDirectory(prefix="pin-") as folder:
            lines += pin(program, version, Path(folder))
    head = [line for line in path.read_text(encoding="utf-8").splitlines() if line.startswith("#")]
    path.write_text("\n".join([*head, *lines]) + "\n", encoding="utf-8")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    what = parser.add_mutually_exclusive_group()
    what.add_argument("--release", action="store_true", help="every program, exactly at the version of the dotfiles")
    what.add_argument("--version", help="write the list from the releases of this version")
    parser.add_argument("--root", type=Path, default=ROOT, help=argparse.SUPPRESS)
    args = parser.parse_args(argv)
    if args.version is not None:
        if not VERSION.fullmatch(args.version):
            parser.error("--version takes X.Y.Z")
        try:
            write(args.root / LIST, args.version)
        except (OSError, ValueError, subprocess.CalledProcessError) as err:
            print(f"pin-programs: nothing was written: {err}", file=sys.stderr)
            return 1
    ours = tomllib.loads((args.root / "defaults/.chezmoidata.toml").read_text(encoding="utf-8"))["dotfiles_version"]
    lines = pins((args.root / LIST).read_text(encoding="utf-8"))
    wrong = faults(lines, ours, args.release)
    for fault in wrong:
        print(f"pin-programs: {fault}", file=sys.stderr)
    if not wrong:
        print(f"pin-programs: {len(lines)} files are pinned" if lines else "pin-programs: no program is pinned; the dotfiles bring their own")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
