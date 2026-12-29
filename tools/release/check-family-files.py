#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Does each repository of the family have the files the table says?

Compares docs/family-files.toml with the default branch of each repository.
A file that is missing without a reason fails, and so does a reason for a file
that is there, so the table in docs/ECOSYSTEM.md cannot drift. dotfiles itself
is read from the checkout, so a pull request that drops a file fails at once.
A file marked `shared` may come from the owner's `.github` repository: GitHub
shows it in every repository that has none of its own.

  check-family-files.py            all of them (weekly)
  check-family-files.py --offline  dotfiles alone, without the network

Reads public pages only, and changes nothing. GH_TOKEN, when set, goes to the
GitHub API alone, for its rate limit.

Exits 0 when the table is right, 1 when it is not, 2 when a repository could
not be read.
"""

import argparse
import json
import os
import subprocess
import sys
import tomllib
import urllib.error
import urllib.request
from pathlib import Path

OWNER = "sebastienrousseau"
LEAD = "dotfiles"
ROOT = Path(__file__).resolve().parents[2]
FOLDERS = ("", ".github/", "docs/")


def tracked(root):
    out = subprocess.run(["git", "-C", str(root), "ls-files"], check=True, capture_output=True, text=True)
    return out.stdout.splitlines()


def published(api, repo):
    request = urllib.request.Request(
        f"{api}/repos/{OWNER}/{repo}/git/trees/HEAD?recursive=1", headers={"User-Agent": "dotfiles-check-family"}
    )
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if token:
        # Unredirected: it never follows a redirect to another host.
        request.add_unredirected_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request, timeout=20) as answer:
        tree = json.loads(answer.read(32 * 1024 * 1024))
    if tree["truncated"]:
        raise ValueError("the list of files is cut short")
    return [item["path"] for item in tree["tree"] if item["type"] == "blob"]


def has(paths, names):
    wanted = [folder + name for folder in FOLDERS for name in names]
    return any(path == name or (name.endswith("/") and path.startswith(name)) for path in paths for name in wanted)


def shared(api):
    """The files of the owner's .github repository; none while there is no such repository."""
    try:
        return published(api, ".github")
    except urllib.error.HTTPError as err:
        if err.code == 404:
            return []
        raise


def faults(member, files, paths, inherited):
    without = member.get("without", {})
    known = {entry["name"] for entry in files}
    out = [f"{name!r} is no file of the table" for name in without if name not in known]
    for entry in files:
        there, reason = has(paths + (inherited if entry.get("shared") else []), entry["any"]), without.get(entry["name"])
        if not there and not reason:
            out.append(f"{entry['name']} is missing, and the table gives no reason")
        if there and reason:
            out.append(f"{entry['name']} is there, but the table says: {reason}")
    return out


def look(member, files, read, inherited):
    """Print one repository's line; 0 as the table says, 1 not, 2 unknown."""
    try:
        found = faults(member, files, read(member["repo"]), inherited())
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as err:
        print(f"  unknown  {member['repo']}: {err}")
        return 2
    for fault in found:
        print(f"  WRONG    {member['repo']}: {fault}")
    if not found:
        print(f"  ok       {member['repo']}: {len(files) - len(member.get('without', {}))} of {len(files)} files")
    return 1 if found else 0


def main():
    parser = argparse.ArgumentParser(description="Compare docs/family-files.toml with the repositories.")
    parser.add_argument("--offline", action="store_true", help="only dotfiles, from the checkout")
    parser.add_argument("--root", type=Path, default=ROOT, help=argparse.SUPPRESS)
    parser.add_argument("--api", default="https://api.github.com", help=argparse.SUPPRESS)
    args = parser.parse_args()

    table = tomllib.loads((args.root / "docs/family-files.toml").read_text(encoding="utf-8"))
    members = [m for m in table["member"] if m["repo"] == LEAD or not args.offline]
    results = [
        look(member, table["file"], lambda repo: tracked(args.root), list)
        if member["repo"] == LEAD
        else look(member, table["file"], lambda repo: published(args.api, repo), lambda: shared(args.api))
        for member in members
    ]
    return max(results)


if __name__ == "__main__":
    sys.exit(main())
