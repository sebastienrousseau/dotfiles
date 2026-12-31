#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The parts that a release is made of (P2.13), and a tree put together from them.

    tools/release/parts.py list [--root TREE] [--commit SHA]
        the list as JSON (release/parts.v1): of each part its repository,
        commit, version, licence, the path it is installed at, and a digest
    tools/release/parts.py assemble --list FILE --from FOLDER --to TREE
        copy FOLDER/<name> of each part to its path in TREE. Nothing is
        downloaded, and nothing is copied before every part has its digest

`files` has one line for each file of a part, sorted by path in byte order:
the SHA-256 of the file, two spaces, `x` when it is executable or `-`, a space,
the path in the part. The digest of the part is the SHA-256 of these lines,
each with a newline. A link is refused.

Exit codes: 0; 1 when a part is missing or is not what the list says; 2 bad usage.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys
import tomllib

SCHEMA = "release/parts.v1"
OWNER = "https://github.com/sebastienrousseau"
LICENCE = "Apache-2.0 OR MIT"
# The programs, whose sources are not under plugins/.
PROGRAMS = {
    "dot-ai-tui": "defaults/dot_local/share/dot-ai-tui",
    "dot-mcp": "defaults/dot_local/share/dot-mcp",
    "dot-policy": "defaults/dot_local/share/dot-policy",
    "dot-ui": "defaults/dot_local/share/dot-ui",
}


class Refused(Exception):
    """A part that is not what the list says."""


def files_of(folder: pathlib.Path) -> list[pathlib.Path]:
    """Every file of a part, by path in byte order."""
    if not folder.is_dir() or folder.is_symlink():
        raise Refused(f"no folder {folder}")
    found = []
    for path in folder.rglob("*"):
        if path.is_symlink():
            raise Refused(f"{path} is a link")
        if path.is_file():
            found.append(path)
    return sorted(found, key=lambda path: path.relative_to(folder).as_posix().encode())


def tracked(root: pathlib.Path) -> set[pathlib.Path] | None:
    """What git tracks in ROOT, so that what a build left there is no part of
    a part; None when ROOT is no checkout."""
    if not (root / ".git").exists():
        return None
    out = subprocess.run(["git", "-C", str(root), "ls-files", "-z"], capture_output=True, text=True, check=True)
    return {root / name for name in out.stdout.split("\0") if name}


def lines_of(folder: pathlib.Path, known: set[pathlib.Path] | None = None) -> list[str]:
    """A line for each file of a part, as the text above says; for the KNOWN
    files only, when they are given."""
    lines = []
    for path in files_of(folder):
        if known is not None and path not in known:
            continue
        content = hashlib.sha256(path.read_bytes()).hexdigest()
        mode = "x" if path.stat().st_mode & 0o100 else "-"
        lines.append(f"{content}  {mode} {path.relative_to(folder).as_posix()}")
    return lines


def digest(lines: list[str]) -> str:
    """The digest of a part with these lines."""
    return hashlib.sha256("".join(f"{line}\n" for line in lines).encode()).hexdigest()


def first_difference(listed: list[str], found: list[str]) -> str:
    """The first file by path that is changed, missing or too many; "" when
    there is none."""
    want, have = ({line[68:]: line[:67] for line in lines} for lines in (listed, found))
    for path in sorted(want.keys() | have.keys(), key=str.encode):
        if path not in have:
            return f"{path} is missing"
        if path not in want:
            return f"{path} is not in the list"
        if want[path] != have[path]:
            return f"{path} is another file"
    return ""


def paths_of(root: pathlib.Path) -> dict[str, str]:
    """Each part's name, and its path in the tree."""
    plugins = sorted(path.parent for path in root.glob("plugins/*/dot-plugin.toml"))
    paths = {f"dot-{path.name}": path.relative_to(root).as_posix() for path in plugins}
    programs = {name: path for name, path in PROGRAMS.items() if (root / path).is_dir()}
    return paths | {f"{name}-program" if name in paths else name: path for name, path in programs.items()}


def make_list(root: pathlib.Path, commit: str) -> dict:
    """The list of ROOT's parts, all of them from the dotfiles' own COMMIT."""
    data = tomllib.loads((root / "defaults/.chezmoidata.toml").read_text(encoding="utf-8"))
    version, known = data["dotfiles_version"], tracked(root)
    return {
        "schema": SCHEMA,
        "version": version,
        "parts": [
            {
                "name": name,
                "repository": f"{OWNER}/dotfiles",
                "commit": commit,
                "version": version,
                "licence": LICENCE,
                "path": path,
                "sha256": digest(lines),
                "files": lines,
            }
            for name, path in paths_of(root).items()
            for lines in [lines_of(root / path, known)]
        ],
    }


def is_inside(path: str) -> bool:
    """Whether PATH stays in the tree it is put in."""
    pure = pathlib.PurePosixPath(path)
    return bool(path) and not pure.is_absolute() and ".." not in pure.parts and "\\" not in path


def check(listed: dict, source: pathlib.Path, tree: pathlib.Path) -> list[tuple[pathlib.Path, pathlib.Path]]:
    """Where each part is and where it goes, once all of them are right."""
    if listed.get("schema") != SCHEMA:
        raise Refused(f"the list is not {SCHEMA}")
    copies = []
    for part in listed["parts"]:
        if not is_inside(part["path"]) or not is_inside(part["name"]):
            raise Refused(f"{part['name']} would go outside of the tree: {part['path']}")
        if (tree / part["path"]).exists():
            raise Refused(f"{part['path']} is there already")
        found = lines_of(source / part["name"])
        if digest(found) != part["sha256"]:
            why = first_difference(part.get("files", found), found)
            raise Refused(f"{part['name']} is not what the list says" + (f": {why}" if why else ""))
        copies.append((source / part["name"], tree / part["path"]))
    return copies


def assemble(listed: dict, source: pathlib.Path, tree: pathlib.Path) -> int:
    """Copy every part to its place; how many there were."""
    copies = check(listed, source, tree)
    for origin, target in copies:
        shutil.copytree(origin, target)
    return len(copies)


def head_of(root: pathlib.Path) -> str:
    """The commit that ROOT is at."""
    out = subprocess.run(["git", "-C", str(root), "rev-parse", "HEAD"], capture_output=True, text=True, check=True)
    return out.stdout.strip()


def parse(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    lister = commands.add_parser("list", help="the parts of a tree, as JSON")
    lister.add_argument("--root", type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[2])
    lister.add_argument("--commit", help="the commit of the tree (default: what git says)")
    builder = commands.add_parser("assemble", help="put a tree together from folders")
    builder.add_argument("--list", type=pathlib.Path, required=True, dest="listed")
    builder.add_argument("--from", type=pathlib.Path, required=True, dest="source")
    builder.add_argument("--to", type=pathlib.Path, required=True, dest="tree")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse(argv)
    try:
        if args.command == "list":
            print(json.dumps(make_list(args.root, args.commit or head_of(args.root)), indent=2))
            return 0
        listed = json.loads(args.listed.read_text(encoding="utf-8"))
        print(f"parts: {assemble(listed, args.source, args.tree)} put together, each with its digest")
        return 0
    except Refused as why:
        print(f"parts: {why}; nothing was copied", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
