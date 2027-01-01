#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check README.md against the workspace README template.

REPO-STANDARD fixes one README shape for every repository: the level-2
headings of ~/Code/README-TEMPLATE.md, in its order. standards-sync
keeps a copy at defaults/Code/README-TEMPLATE.md, which this check
reads, so the expected order never drifts from the standard. It also
reports a `{{TOKEN}}` left unresolved outside code, a Quick Start more
than 90 lines down (REPO-STANDARD: "within one screen of the top"), and a
Documentation section that does not open with the family's four links:
User Manual (the published site), API reference, Development and
Ecosystem map, labelled and ordered the same in every repository.

For the whole family it also holds: a logo and a demo that come from
cloudcdn.pro, as every image but a badge does; the badges of the template in
its order; each section linked under Contents; the heads of the tables as in
the template; and, where the template has an ecosystem section, the
components of docs/ecosystem.toml, each in its row.

    tools/ci/check-readme-template.py            # report: annotate, exit 0
    tools/ci/check-readme-template.py --enforce  # exit 1 on any finding
    tools/ci/check-readme-template.py --readme ../dot-ai/README.md --enforce

CI runs it with --enforce in the docs-lint job (Doc Drift).
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "tools/docs"))

import gen_ecosystem  # noqa: E402  (the folder is on the path from here on)

H1 = re.compile(r'<h1 align="center">([^<]+)</h1>')
H2 = re.compile(r"(?m)^## (.+?)\s*$")
TOKEN = re.compile(r"\{\{[A-Z][A-Z0-9_]*\}\}")
FENCE = re.compile(r"(?ms)^```.*?^```[^\n]*$|`[^`\n]*`")
QUICK_START_MAX_LINE = 90
MAX_LINES = 450
# The first line of the Documentation section. Labels and order are fixed;
# each repository supplies its own targets, the manual as an https URL.
DOC_LINKS = re.compile(
    r"^\*\*\[User Manual\]\(https://[^)\s]+\)"
    r" · \[API reference\]\([^)\s]+\)"
    r" · \[Development\]\([^)\s]*DEVELOPMENT\.md\)"
    r" · \[Ecosystem map\]\([^)\s]+\)\*\*$"
)


def template_headings(template: str, project: str) -> list[str]:
    """The template's level-2 headings, with the project name filled in."""
    return [h.replace("{{PROJECT_NAME}}", project) for h in H2.findall(template)]


def heading_findings(readme: str, required: list[str]) -> list[str]:
    """Missing, unexpected or reordered level-2 headings."""
    actual = H2.findall(readme)
    if actual == required:
        return []
    findings = [f"missing heading: {h}" for h in required if h not in actual]
    findings += [f"unexpected heading: {h}" for h in actual if h not in required]
    return findings or ["required headings are out of order"]


def token_findings(readme: str) -> list[str]:
    """Template variables left in prose (code spans and blocks are skipped)."""
    prose = FENCE.sub("", readme)
    return [
        f"unresolved template variable: {t}" for t in sorted(set(TOKEN.findall(prose)))
    ]


def quick_start_findings(readme: str) -> list[str]:
    """A Quick Start heading further down than one screen, or README over MAX_LINES."""
    lines = readme.splitlines()
    found: list[str] = []
    if len(lines) > MAX_LINES:
        found.append(
            f"README.md is {len(lines)} lines; it must be {MAX_LINES} lines or fewer (P1.38)"
        )
    for number, line in enumerate(lines, start=1):
        if line.strip() == "## Quick Start":
            if number > QUICK_START_MAX_LINE:
                found.append(
                    f"Quick Start is at line {number}; it must be at line {QUICK_START_MAX_LINE} or above"
                )
            break
    return found


def documentation_findings(readme: str) -> list[str]:
    """A Documentation section whose first line is not the four links."""
    lines = readme.splitlines()
    if "## Documentation" not in (ln.strip() for ln in lines):
        return []
    start = [ln.strip() for ln in lines].index("## Documentation") + 1
    first = next((ln.strip() for ln in lines[start:] if ln.strip()), "")
    if DOC_LINKS.match(first):
        return []
    expected = (
        "**[User Manual](https://...) · [API reference](...) · "
        "[Development](DEVELOPMENT.md) · [Ecosystem map](...)**"
    )
    return [f"Documentation must open with the four documentation links: {expected}"]


IMAGE = re.compile(r"<img\b[^>]*>")
ATTRIBUTE = re.compile(r'(\w+)="([^"]*)"')
CDN = re.compile(r"https://cloudcdn\.pro/[\w.-]+/v\d+/")
BADGE_HOSTS = (
    "https://img.shields.io/",
    "https://api.scorecard.dev/",
    "https://www.bestpractices.dev/",
    "https://glama.ai/mcp/servers/",
)
TABLE_HEAD = re.compile(r"(?m)^(\|.*\|)\n\| *:?-")


def images_of(text: str) -> list[dict[str, str]]:
    return [dict(ATTRIBUTE.findall(tag)) for tag in IMAGE.findall(text)]


def image_findings(readme: str, template: str) -> list[str]:
    """The logo, the badges and the demo of the template, each from its host."""
    images = images_of(readme)
    badges = [i.get("alt", "") for i in images if i.get("src", "").startswith(BADGE_HOSTS)]
    found = [
        f"an image that is not from cloudcdn.pro: {i.get('src', '')}"
        for i in images
        if not CDN.match(i.get("src", "")) and not i.get("src", "").startswith(BADGE_HOSTS)
    ]
    found += [f"an image without alt text: {i['src']}" for i in images if "src" in i and not i.get("alt")]
    wanted = [i["alt"].split("{{")[0] for i in images_of(template)]
    if any(word.startswith("Build") for word in wanted):
        drawn = [i for i in images if CDN.match(i.get("src", ""))]
        for what, folder in (("logo", "/logos/"), ("demo", "/demo-")):
            if not any(folder in i["src"] for i in drawn):
                found.append(f"no {what} from cloudcdn.pro")
        required = ["Build", "Registry", "Docs", "OpenSSF Scorecard", "License: ", "Minimum toolchain"]
        places = [next((n for n, b in enumerate(badges) if b.startswith(w)), -1) for w in required]
        found += [f"missing badge: {w.strip(': ')}" for w, at in zip(required, places) if at < 0]
        if -1 not in places and places != sorted(places):
            found.append("the badges are not in the order of the template")
    return found


def contents_findings(readme: str, required: list[str]) -> list[str]:
    """Each section has its link under Contents."""
    sections = re.split(r"(?m)^## .*$", readme)
    contents = sections[1] if required[:1] == ["Contents"] and len(sections) > 1 else ""
    if "](#" not in contents:
        return []
    links = set(re.findall(r"\]\(#([^)]+)\)", contents))
    anchors = {h: re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-") for h in required[1:]}
    return [f"Contents does not link to: {h}" for h, anchor in anchors.items() if anchor not in links]


def table_findings(readme: str, template: str) -> list[str]:
    """A table whose head has no variable keeps it, in each section."""
    found = []
    for section in re.split(r"(?m)^## ", template)[1:]:
        title = section.splitlines()[0]
        head = TABLE_HEAD.search(section)
        own = readme.split(f"\n## {title}\n", 1)
        if "{{" in title or not head or "{{" in head[1] or len(own) < 2:
            continue
        if head[1] not in own[1].split("\n## ", 1)[0]:
            found.append(f"{title} needs the table {head[1]}")
    return found


def ecosystem_findings(readme: str, required: list[str]) -> list[str]:
    """The list of the family is that of docs/ecosystem.toml."""
    if not any(h.endswith(" ecosystem") for h in required):
        return []
    components = gen_ecosystem.components_of(REPO_ROOT)
    if gen_ecosystem.readme_table(components) in readme:
        return []
    absent = [c["repo"] for c in components if gen_ecosystem.readme_row(c) not in readme]
    return [
        "the ecosystem table is not that of docs/ecosystem.toml"
        f" ({', '.join(absent) or 'other rows or order'}): run tools/docs/gen_ecosystem.py"
    ]


def findings_for(readme: str, template: str) -> list[str]:
    """Every finding for one README, or a single blocking one."""
    match = H1.search(readme)
    if not match:
        return ['centred project <h1 align="center"> missing']
    required = template_headings(template, match.group(1).strip())
    docs = documentation_findings(readme) if "Documentation" in required else []
    return (
        heading_findings(readme, required)
        + token_findings(readme)
        + quick_start_findings(readme)
        + docs
        + image_findings(readme, template)
        + contents_findings(readme, required)
        + table_findings(readme, template)
        + ecosystem_findings(readme, required)
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--readme", type=Path, default=REPO_ROOT / "README.md")
    parser.add_argument(
        "--template", type=Path, default=REPO_ROOT / "defaults/Code/README-TEMPLATE.md"
    )
    parser.add_argument(
        "--enforce", action="store_true", help="exit 1 when anything is found"
    )
    args = parser.parse_args()

    findings = findings_for(
        args.readme.read_text(encoding="utf-8"),
        args.template.read_text(encoding="utf-8"),
    )
    level = "error" if args.enforce else "warning"
    for finding in findings:
        print(f"::{level} file={args.readme.name}::README template: {finding}")
    if not findings:
        print(f"{args.readme.name} matches the README template")
    return 1 if findings and args.enforce else 0


if __name__ == "__main__":
    sys.exit(main())
