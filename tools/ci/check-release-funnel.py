#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Enforce the single-release-PR funnel (P0.6 / F47).

When a release pull request (head `feat/v*` targeting `main`) is open,
topic pull requests targeting `main` must land on the release branch instead
of bypassing it. Dependabot PRs are exempt.

Exit 0 when the PR is allowed, 1 with an explanation on stderr otherwise.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from pathlib import Path


def load_open_prs(json_file: Path | None, repo: str | None) -> list[dict]:
    """Return open PR dicts with number, headRefName, and baseRefName."""
    if json_file is not None:
        return json.loads(json_file.read_text(encoding="utf-8"))
    cmd = [
        "gh",
        "pr",
        "list",
        "--state",
        "open",
        "--json",
        "number,headRefName,baseRefName",
    ]
    if repo:
        cmd += ["-R", repo]
    out = subprocess.run(cmd, check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def check_funnel(
    head: str, base: str, open_prs: list[dict], pr_number: int | None = None
) -> list[str]:
    """Return error lines when a topic PR targets main beside an open feat/v* PR."""
    if base != "main":
        return []
    if head.startswith("feat/v") or head.startswith("dependabot/"):
        return []
    release_prs = [
        pr
        for pr in open_prs
        if pr.get("baseRefName") == "main"
        and str(pr.get("headRefName", "")).startswith("feat/v")
        and (pr_number is None or pr.get("number") != pr_number)
    ]
    if not release_prs:
        return []
    names = ", ".join(
        f"#{pr['number']} ({pr['headRefName']})" for pr in release_prs
    )
    return [
        f"release funnel (P0.6): PR from '{head}' targets 'main' while release PR {names} is open; "
        "fold this work into the release branch instead."
    ]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--head", required=True, help="PR head branch name")
    parser.add_argument("--base", required=True, help="PR base branch name")
    parser.add_argument("--pr-number", type=int, default=None)
    parser.add_argument("--repo", default=None)
    parser.add_argument(
        "--open-prs-json",
        type=Path,
        default=None,
        help="read open PRs from a JSON file instead of querying GitHub",
    )
    args = parser.parse_args(argv)
    open_prs = load_open_prs(args.open_prs_json, args.repo)
    errors = check_funnel(args.head, args.base, open_prs, args.pr_number)
    for err in errors:
        print(err, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
