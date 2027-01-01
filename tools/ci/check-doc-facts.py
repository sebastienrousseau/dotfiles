#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check statements in the documents against the files they are about.

Each rule below is a statement that was once wrong. A page that says it again
fails with its file and line, and what is true.

Usage: check-doc-facts.py [--root DIR]
Exit codes: 0 all true; 1 one line per problem.
"""

from __future__ import annotations

import argparse
import re
import sys
from collections.abc import Iterator
from pathlib import Path

# Pages that record what was once true, or belong to somebody else's project.
HISTORY = ("CHANGELOG.md", "docs/archive/", "docs/adr/", "docs/articles/", "docs/GOLD-STANDARD-AUDIT.md",
           "docs/IMPLEMENTATION-PLAN.md", "docs/operations/HARD_AUDIT_2026.md", "docs/operations/RFC_",
           "docs/operations/ROADMAP", "defaults/Code/", "tests/")


def paragraphs(text: str) -> Iterator[tuple[int, str]]:
    """(number of its first line, text) of each block between blank lines."""
    for block in re.finditer(r"(?:.*\S.*(?:\n|$))+", text):
        yield text.count("\n", 0, block.start()) + 1, block[0]


def current(root: Path) -> Iterator[tuple[str, int, str]]:
    """(page, line number, paragraph) of every document a reader takes as current."""
    for folder in (".", "docs", "defaults", "install", "examples"):
        found = (root / folder).glob("*.md") if folder == "." else (root / folder).rglob("*.md")
        for path in sorted(found):
            page = path.relative_to(root).as_posix()
            if page.startswith(HISTORY):
                continue
            for number, text in paragraphs(path.read_text(encoding="utf-8")):
                yield page, number, text


def typed_pull(root: Path) -> Iterator[str]:
    """`git pull` as the way to update. install.sh leaves a checkout at a
    release tag, where it answers "Already up to date" and changes nothing."""
    warned = re.compile(r"Do not run `git pull`|check nothing|\| `gp` \|")
    for page, number, text in current(root):
        if re.search(r"\bgit pull\b", text) and not warned.search(text):
            yield f"{page}:{number}: `git pull` updates nothing on an installed copy: say `dot update`"


def login_shell(root: Path) -> Iterator[str]:
    """`default_shell` chooses what Ghostty and Zellij start, not the login shell."""
    for page, number, text in current(root):
        if re.search(r"default login\s+shell", text):
            yield f"{page}:{number}: the login shell is not changed: say the shell Ghostty and Zellij start"


def fleet_apply(root: Path) -> Iterator[str]:
    """What `dot fleet apply` runs on each host is what its script says."""
    script = root / "plugins/fleet/libexec/fleet/apply.sh"
    default = re.search(r'effective_cmd="\$\{cmd:-([^}]*)\}"', script.read_text(encoding="utf-8")) if script.is_file() else None
    for page, number, text in current(root):
        for line in text.splitlines():
            says = re.search(r"every host runs: (.*?)\s*$|`dot fleet apply` runs `([^`]*)`", line)
            if says and default and (says[1] or says[2]) != default[1]:
                yield f"{page}:{number}: `dot fleet apply` runs `{default[1]}`, not `{says[1] or says[2]}`"


def installer(root: Path) -> Iterator[str]:
    """The commands that download the installer are README's, word for word, and
    a page that only starts it says where they are."""
    used, fetched = '"$installer_dir/dotfiles-install.sh"', re.compile(
        r'curl -fsSLo "\$installer_dir/\S+ \S+|echo "[0-9a-f]{64}  \$installer_dir/.* -c -')
    readme = root / "README.md"
    right = fetched.findall(readme.read_text(encoding="utf-8")) if readme.is_file() else []
    for path in sorted((root / "docs").rglob("*.md")) + sorted((root / "defaults").rglob("*.md")):
        page, text = path.relative_to(root).as_posix(), path.read_text(encoding="utf-8")
        if page.startswith(HISTORY) or used not in text:
            continue
        if fetched.search(text) and fetched.findall(text) != right:
            yield f"{page}: the download commands differ from README.md's"
        elif not fetched.search(text) and "guides/INSTALL.md" not in text:
            yield f"{page}: starts the installer, and does not say where it is downloaded: name docs/guides/INSTALL.md"


ARCHIVED = "> **Archived.** This page is kept as a record. It describes an earlier version and is not updated.\n"


def archive(root: Path) -> Iterator[str]:
    """An archived page says so under its title; a current page cites no
    section of a roadmap: those pages are now short pointers."""
    for path in sorted((root / "docs/archive").glob("*.md")):
        if not re.search(r"^# .*\n\n" + re.escape(ARCHIVED), path.read_text(encoding="utf-8"), re.M):
            yield f"{path.relative_to(root).as_posix()}: under the title goes: {ARCHIVED.strip()}"
    for page, number, text in current(root):
        if not page.startswith("defaults/dot_claude/") and re.search(r"ROADMAP\w*(?:\.md)?`? (?:§|workstream)", text):
            yield f"{page}:{number}: cites a section of a roadmap that no longer has sections"


# Built on their own (docs/manual, docs/site), the site's first page, a record,
# or a page that moved: finalize-site.py leads from its address to the new one.
UNLISTED = ("docs/manual/", "docs/site/", "docs/archive/", "docs/index.md", "docs/architecture/ARCHITECTURE.md", "docs/operations/ROADMAP.md")


def contents(root: Path) -> Iterator[str]:
    """Every page of docs/ is in the site's contents, and every entry is a page."""
    toc = root / "docs/_toc.yml"
    if not toc.is_file():
        return
    listed = {f"docs/{name}" for name in re.findall(r"^\s*- (?:file: )?(\S+\.md)$", toc.read_text(encoding="utf-8"), re.M)}
    there = {path.relative_to(root).as_posix() for path in (root / "docs").rglob("*.md")}
    yield from (f"docs/_toc.yml: no such page: {page}" for page in sorted(listed - there))
    yield from (f"{page}: not in docs/_toc.yml, so the site does not show it" for page in sorted(there - listed)
                if not page.startswith(UNLISTED))


RULES = (typed_pull, login_shell, fleet_apply, installer, archive, contents)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    root = parser.parse_args().root
    problems = [problem for rule in RULES for problem in rule(root)]
    for problem in problems:
        print(problem, file=sys.stderr)
    if not problems:
        print(f"doc facts: {len(RULES)} rules hold")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
