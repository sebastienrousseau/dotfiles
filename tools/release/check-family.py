#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Is the dot family released at one version (ADR-021, plan P2.3)?

Compares the latest published release of dot-top and dotfiles.github.io, and
the version https://dotfiles.io tells people to install, with the releases of
dotfiles. Between v0.2.568 and v0.2.575 the first two were never released, and
the site went on installing v0.2.567, with nothing to say so.

  check-family.py                  the weekly check: a member may be at the
                                   newest dotfiles release, or at any since
                                   the newest that is a day old
  check-family.py --version X.Y.Z  the release step: all exactly at X.Y.Z

Reads public pages only, and changes nothing. GH_TOKEN, when set, goes to the
GitHub API alone, for its rate limit. It compares published releases: not what
is in them, nor the npm, Homebrew, Scoop and AUR packages.

Exits 0 when all agree, 1 when one does not, 2 when one could not be read.
"""

import argparse
import datetime
import json
import os
import re
import sys
import urllib.request

OWNER = "sebastienrousseau"
LEAD = "dotfiles"
MEMBERS = ("dot-top", "dotfiles.github.io")
VERSION = re.compile(r"v?(\d+)\.(\d+)\.(\d+)")
INSTALLS = re.compile(r"\bInstall v(\d+\.\d+\.\d+)\b")


def version(text):
    match = VERSION.fullmatch(text)
    if not match:
        raise argparse.ArgumentTypeError(f"{text!r} is not a version (X.Y.Z)")
    return tuple(int(part) for part in match.groups())


def show(parts):
    return ".".join(str(part) for part in parts)


def fetch(url, token=None):
    request = urllib.request.Request(url, headers={"User-Agent": "dotfiles-check-family"})
    if token:
        # Unredirected: it never follows a redirect to another host.
        request.add_unredirected_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(request, timeout=20) as answer:
        return answer.read(8 * 1024 * 1024).decode("utf-8")


def releases(api, repo):
    """repo's published X.Y.Z releases as {version: when}."""
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    found = json.loads(fetch(f"{api}/repos/{OWNER}/{repo}/releases?per_page=100", token))
    out = {
        version(item["tag_name"]): datetime.datetime.strptime(item["published_at"], "%Y-%m-%dT%H:%M:%S%z")
        for item in found
        if not item["draft"] and not item["prerelease"] and VERSION.fullmatch(item["tag_name"])
    }
    if not out:
        raise ValueError("no published release")
    return out


def accepted(published, grace):
    """The lowest and highest version a member may be at."""
    settled = datetime.datetime.now(datetime.timezone.utc) - grace
    old = [number for number, when in published.items() if when <= settled]
    return max(old or published), max(published)


def on_site(url):
    """The versions the page tells people to install: one, when it is whole."""
    found = {version(text) for text in INSTALLS.findall(fetch(url))}
    if not found:
        raise ValueError("the page names no version to install")
    return found


def look(name, read, low, high):
    """Print one member's line; 0 in step, 1 not, 2 unknown."""
    try:
        found = read()
    except (OSError, ValueError, KeyError, TypeError, argparse.ArgumentTypeError) as err:
        print(f"  unknown  {name}: {err}")
        return 2
    wanted = show(high) if low == high else f"{show(low)} to {show(high)}"
    in_step = all(low <= number <= high for number in found)
    print(f"  {'ok     ' if in_step else 'BEHIND ' if min(found) < low else 'AHEAD  '}  {name}: "
          f"{', '.join(show(number) for number in sorted(found))} (expected {wanted})")
    return 0 if in_step else 1


def main():
    parser = argparse.ArgumentParser(description="Check that the dot family is released at one version.")
    parser.add_argument("--version", type=version, help="every member must be at exactly this")
    parser.add_argument("--grace-hours", type=float, default=24, help="how long a release may take (default 24)")
    parser.add_argument("--api", default="https://api.github.com", help=argparse.SUPPRESS)
    parser.add_argument("--site", default="https://dotfiles.io/", help=argparse.SUPPRESS)
    args = parser.parse_args()

    low = high = args.version
    members = (LEAD, *MEMBERS)
    if low is None:
        members = MEMBERS
        try:
            low, high = accepted(releases(args.api, LEAD), datetime.timedelta(hours=args.grace_hours))
        except (OSError, ValueError, KeyError, TypeError) as err:
            print(f"check-family: cannot read the releases of {LEAD}: {err}", file=sys.stderr)
            return 2
        print(f"  release  {LEAD}: {show(high)}")
    readers = [(repo, lambda repo=repo: {max(releases(args.api, repo))}) for repo in members]
    readers.append((args.site, lambda: on_site(args.site)))
    results = [look(name, read, low, high) for name, read in readers]
    return 2 if 2 in results else max(results)


if __name__ == "__main__":
    sys.exit(main())
