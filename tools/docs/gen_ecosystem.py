#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Render docs/ecosystem.toml and docs/family-files.toml into docs/ECOSYSTEM.md,
and docs/ecosystem.toml into README.md.

Each table sits between its `BEGIN GENERATED: <source>` and `END GENERATED`
comments; the prose around them is written by hand and left alone. Every home path must exist, so the map cannot point at code that
moved.

    tools/docs/gen_ecosystem.py                 # rewrite the tables
    tools/docs/gen_ecosystem.py --check         # exit 1 when one is stale
    tools/docs/gen_ecosystem.py --readme FILE   # the README of another repository,
                                                # with --check too
"""

from __future__ import annotations

import argparse
import re
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path("docs/ecosystem.toml")
FILES = Path("docs/family-files.toml")
TARGET = Path("docs/ECOSYSTEM.md")
END = "<!-- END GENERATED -->"
README = Path("README.md")
GITHUB = "https://github.com/sebastienrousseau"


def name_of(c: dict) -> str:
    """The component, with a link when its repository is there."""
    return f"[`{c['repo']}`]({GITHUB}/{c['repo']})" if c["own"] else f"`{c['repo']}`"


def command_of(c: dict) -> str:
    return f"`{c['command']}`" if c["command"] else ""


def row(c: dict) -> str:
    home = ", ".join(f"`{h}`" for h in c["home"])
    where = "its own" if c["own"] else "this one"
    return f"| {name_of(c)} | {command_of(c)} | {c['kind']} | {c['purpose']} | {home} | {where} |"


def readme_row(c: dict) -> str:
    said = f" ({command_of(c)})" if c["command"] not in ("", c["repo"]) else ""
    return f"| {name_of(c)}{said} | {c['purpose']} | {c['use']} |"


def begin(source: Path) -> str:
    return f"<!-- BEGIN GENERATED: {source} -->"


def block(source: Path, heads: list[str], rows: list[str]) -> str:
    lines = [
        begin(source),
        f"<!-- Do not edit: run `make generate` after changing {source}. -->",
        "",
        "| " + " | ".join(heads) + " |",
        "|" + "---|" * len(heads),
        *rows,
        "",
        END,
    ]
    return "\n".join(lines)


def table(components: list[dict]) -> str:
    heads = ["Repository", "Command", "Kind", "What it does", "Folders here", "Its repository"]
    return block(SOURCE, heads, [row(c) for c in components])


def readme_table(components: list[dict]) -> str:
    """The same block in the README of every repository, in the template's form."""
    return "\n".join(
        [
            begin(SOURCE),
            "",
            "| Component | Purpose | Use case |",
            "| :--- | :--- | :--- |",
            *(readme_row(c) for c in components),
            "",
            END,
        ]
    )


def files_table(family: dict) -> str:
    """One row per file, one column per repository: yes, or why not."""
    members = family["member"]
    rows = [
        f"| {entry['name']} | "
        + " | ".join(m.get("without", {}).get(entry["name"], "yes") for m in members)
        + " |"
        for entry in family["file"]
    ]
    return block(FILES, ["File", *(f"`{m['repo']}`" for m in members)], rows)


def put(doc: str, source: Path, fresh: str, target: Path = TARGET) -> tuple[str, list[str]]:
    pattern = re.compile(re.escape(begin(source)) + r".*?" + re.escape(END), re.DOTALL)
    if not pattern.search(doc):
        return doc, [f"{target} has no {begin(source)} ... {END} block"]
    return pattern.sub(lambda _: fresh, doc, count=1), []


def missing_homes(root: Path, components: list[dict]) -> list[str]:
    return [h for c in components for h in c["home"] if not (root / h).exists()]


def components_of(root: Path) -> list[dict]:
    return tomllib.loads((root / SOURCE).read_text(encoding="utf-8"))["component"]


def render(root: Path) -> tuple[str, str, list[str]]:
    """(current document, document with a fresh table, problems)."""
    components = components_of(root)
    doc = (root / TARGET).read_text(encoding="utf-8")
    fresh, problems = put(doc, SOURCE, table(components))
    if (root / FILES).exists():
        fresh, more = put(fresh, FILES, files_table(tomllib.loads((root / FILES).read_text())))
        problems += more
    problems += [f"{SOURCE}: home {h} does not exist" for h in missing_homes(root, components)]
    return doc, fresh, problems


def render_readme(root: Path, readme: Path) -> tuple[str, str, list[str]]:
    doc = readme.read_text(encoding="utf-8")
    fresh, problems = put(doc, SOURCE, readme_table(components_of(root)), readme)
    return doc, fresh, problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 when stale")
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--readme", type=Path, help="only this README, of another repository")
    args = parser.parse_args()
    if args.readme:
        pages = {args.readme: render_readme(args.root, args.readme)}
    else:
        own = args.root / README
        pages = {args.root / TARGET: render(args.root), own: render_readme(args.root, own)}
    problems = [problem for _, _, found in pages.values() for problem in found]
    if args.check and not problems:
        problems = [
            f"{page} is stale; run `make generate`, or this with --readme for another repository"
            for page, (doc, fresh, _) in pages.items()
            if doc != fresh
        ]
    for problem in problems:
        print(f"gen_ecosystem: {problem}", file=sys.stderr)
    if problems:
        return 1
    if not args.check:
        for page, (_, fresh, _) in pages.items():
            page.write_text(fresh, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
