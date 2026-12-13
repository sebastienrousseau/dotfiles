#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Audit a published release's title and notes (WP-L4.6, F29).

Release notes are written by hand, and twice in three weeks releases
shipped without their `## Checksums` section. This reads a release with
`gh release view` (or a JSON file of the same shape) and checks:

  - the title is `dotfiles <version>`;
  - the first section is `## Highlights ⭐️`, followed later by
    `## What's Changed` and then `## Checksums`;
  - the Checksums block lists every asset once, with the SHA-256 GitHub
    computed for it;
  - the last line is the `**Full Changelog**` compare link ending in the tag;
  - there is no em dash.

With `--fix`, a missing or stale Checksums section is rebuilt from the
assets' digests, a Full Changelog line that is not last is moved to the end,
and the result is written back with `gh release edit`; nothing else is
changed, so any other problem still fails.

Exit 0 when the release passes (after a fix, if one was made), 1 with one
line per problem otherwise, 2 on a usage or `gh` error.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = "sebastienrousseau/dotfiles"
HIGHLIGHTS = "## Highlights ⭐️"
CHANGES = "## What's Changed"
CHECKSUMS = "## Checksums"
INTRO = "SHA-256 of every asset attached to this release:"
EM_DASH = "—"
SUM_LINE = re.compile(r"^([0-9a-f]{64})  (\S+)$")


def headings(body: str) -> list[str]:
    """The body's `## ` headings, in order."""
    return [line.rstrip() for line in body.splitlines() if line.startswith("## ")]


def asset_sums(assets: list[dict]) -> dict[str, str]:
    """Asset name to SHA-256 hex, from GitHub's `sha256:<hex>` digests."""
    sums = {}
    for asset in assets:
        digest = asset.get("digest") or ""
        if digest.startswith("sha256:"):
            sums[asset["name"]] = digest.removeprefix("sha256:")
    return sums


def listed_sums(body: str) -> dict[str, str]:
    """Asset name to SHA-256 hex, as the Checksums section lists them."""
    _, _, section = body.partition(CHECKSUMS)
    sums = {}
    for line in section.splitlines():
        match = SUM_LINE.match(line.strip())
        if match:
            sums[match.group(2)] = match.group(1)
    return sums


def section_problems(body: str) -> list[str]:
    """Problems with the order and presence of the sections."""
    found = headings(body)
    problems = []
    if not found or found[0] != HIGHLIGHTS:
        problems.append(f"the first section is not '{HIGHLIGHTS}'")
    for name in (CHANGES, CHECKSUMS):
        if name not in found:
            problems.append(f"no '{name}' section")
    both = CHANGES in found and CHECKSUMS in found
    if both and found.index(CHECKSUMS) < found.index(CHANGES):
        problems.append(f"'{CHECKSUMS}' comes before '{CHANGES}'")
    return problems


def checksum_problems(body: str, assets: list[dict]) -> list[str]:
    """Problems with the Checksums block against the assets' digests."""
    if CHECKSUMS not in headings(body):
        return []
    want, have = asset_sums(assets), listed_sums(body)
    problems = [
        f"Checksums does not list {name}" for name in sorted(want.keys() - have.keys())
    ]
    problems += [
        f"Checksums lists {name}, which is not an asset"
        for name in sorted(have.keys() - want.keys())
    ]
    problems += [
        f"Checksums gives the wrong SHA-256 for {name}"
        for name in sorted(want.keys() & have.keys())
        if want[name] != have[name]
    ]
    return problems


def tail_problems(body: str, tag: str, repo: str) -> list[str]:
    """Problems with the closing Full Changelog line."""
    lines = [line.strip() for line in body.splitlines() if line.strip()]
    last = lines[-1] if lines else ""
    prefix = f"**Full Changelog**: https://github.com/{repo}/compare/"
    if not (last.startswith(prefix) and last.endswith(f"...{tag}")):
        return [f"the last line is not the Full Changelog link ending in ...{tag}"]
    return []


def problems(release: dict, tag: str, repo: str) -> list[str]:
    """Every problem with the release's title and notes."""
    body = release.get("body") or ""
    found = []
    title = f"dotfiles {tag.removeprefix('v')}"
    if release.get("name") != title:
        found.append(f"the title is '{release.get('name')}', not '{title}'")
    found += section_problems(body)
    found += checksum_problems(body, release.get("assets") or [])
    found += tail_problems(body, tag, repo)
    if EM_DASH in body or EM_DASH in (release.get("name") or ""):
        found.append("the notes contain an em dash")
    return found


def checksum_section(assets: list[dict]) -> str:
    """The Checksums section for the assets, in the published form."""
    sums = asset_sums(assets)
    rows = "\n".join(f"{sums[name]}  {name}" for name in sorted(sums))
    return f"{CHECKSUMS}\n\n{INTRO}\n\n```text\n{rows}\n```\n"


def without_checksums(lines: list[str]) -> list[str]:
    """The lines with any Checksums section and Full Changelog line removed."""
    kept, skipping = [], False
    for line in lines:
        if line.rstrip() == CHECKSUMS:
            skipping = True
        elif line.startswith("## "):
            skipping = False
        if not skipping and not line.startswith("**Full Changelog**"):
            kept.append(line)
    while kept and not kept[-1].strip():
        kept.pop()
    return kept


def fixed_body(body: str, assets: list[dict]) -> str:
    """The body with its Checksums section rebuilt from the assets and the
    Full Changelog line, if there is one, moved to the end."""
    lines = body.rstrip("\n").split("\n")
    changelog = [line for line in lines if line.startswith("**Full Changelog**")]
    out = (
        without_checksums(lines)
        + [""]
        + checksum_section(assets).rstrip("\n").split("\n")
    )
    if changelog:
        out += ["", changelog[-1]]
    return "\n".join(out) + "\n"


def gh(*args: str) -> str:
    """Run gh and return its output; raise on failure."""
    return subprocess.run(
        ["gh", *args], check=True, capture_output=True, text=True
    ).stdout


def load(args: argparse.Namespace) -> dict:
    """The release, from --json-file or from GitHub."""
    if args.json_file:
        return json.loads(Path(args.json_file).read_text(encoding="utf-8"))
    out = gh("release", "view", args.tag, "-R", args.repo, "--json", "name,body,assets")
    return json.loads(out)


def write_back(args: argparse.Namespace, body: str, title: str | None = None) -> None:
    """Store the corrected title and body in --json-file or on GitHub."""
    if args.json_file:
        path = Path(args.json_file)
        release = json.loads(path.read_text(encoding="utf-8"))
        release["body"] = body
        if title is not None:
            release["name"] = title
        path.write_text(
            json.dumps(release, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        return
    with tempfile.NamedTemporaryFile(
        "w", suffix=".md", encoding="utf-8", delete=False
    ) as notes:
        notes.write(body)
    try:
        cmd = ["release", "edit", args.tag, "-R", args.repo, "--notes-file", notes.name]
        if title is not None:
            cmd += ["--title", title]
        gh(*cmd)
    finally:
        Path(notes.name).unlink(missing_ok=True)


def fixable(found: list[str], body: str, fix_title: bool = False) -> bool:
    """Whether a rebuilt Checksums section, tail, or title corrects any problem."""
    misplaced_tail = "**Full Changelog**" in body and any(
        "Full Changelog" in problem for problem in found
    )
    bad_title = fix_title and any(
        problem.startswith("the title is ") for problem in found
    )
    return misplaced_tail or bad_title or any("Checksums" in problem for problem in found)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("tag", help="the release tag, for example v0.2.566")
    parser.add_argument("--repo", default=REPO)
    parser.add_argument(
        "--json-file", help="read (and with --fix, write) this file instead of GitHub"
    )
    parser.add_argument(
        "--fix",
        action="store_true",
        help="rebuild the Checksums section and move the Full Changelog line last",
    )
    parser.add_argument(
        "--fix-title",
        action="store_true",
        help="also set the release title to 'dotfiles <version>' when it disagrees",
    )
    args = parser.parse_args(argv)
    try:
        release = load(args)
        found = problems(release, args.tag, args.repo)
        if args.fix and fixable(found, release.get("body") or "", args.fix_title):
            expected_title = (
                f"dotfiles {args.tag.removeprefix('v')}" if args.fix_title else None
            )
            write_back(
                args,
                fixed_body(release.get("body") or "", release.get("assets") or []),
                title=expected_title,
            )
            print(
                f"{args.tag}: Checksums and Full Changelog rebuilt from {len(asset_sums(release.get('assets') or []))} assets"
            )
            release = load(args)
            found = problems(release, args.tag, args.repo)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"{args.tag}: {error}", file=sys.stderr)
        return 2
    for problem in found:
        print(f"{args.tag}: {problem}")
    if not found:
        print(f"{args.tag}: release notes pass")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
