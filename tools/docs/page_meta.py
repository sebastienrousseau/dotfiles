# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What a search engine and a reader are told about a page of the docs.

Its title and description from its own words, the dates of its source in git,
and its structured data (schema.org). docs/site/PUBLISHING.md says why each is
there, and tools/docs/check-pages.py holds the built pages to it.
"""

from __future__ import annotations

import html
import json
import re
import subprocess
from datetime import date
from pathlib import Path

TITLE_MOST = 65
# "ADR-011" alone would not say what the page is about.
FIRST_PART_LEAST = 20
DESCRIPTION_LEAST, DESCRIPTION_MOST = 70, 160
QUESTION = re.compile(r"^### (.+\?)\n+(?!#)((?:(?!\n#)[\s\S])+)", re.MULTILINE)
FENCED = re.compile(r"^(```|~~~).*?^\1[ \t]*$", re.MULTILINE | re.DOTALL)
STATUS = re.compile(r"(Status|Date|Generated):|Accepted\b|\d{4}-\d{2}-\d{2}$")
NOT_PROSE = re.compile(r"\s*(?:[#>|<`+!*-][ \t|<!`]|\||#|<|```|\d+\.|!\[|\*\*[^*]+:\*\*|---)")


def plain(text: str) -> str:
    """Markdown as plain words, in quotes that no attribute or JSON trips over."""
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", text)
    # What stands in code is said as it is: a "*" there is no emphasis.
    pieces = re.split(r"`([^`]*)`", text)
    pieces[::2] = [re.sub(r"\*|<[^>]+>|\\(?=\W)", "", piece) for piece in pieces[::2]]
    text = " ".join("".join(pieces).split())
    text = re.sub(r'"([^"]*)"', r"“\1”", text).replace('"', "”")
    # ssg reads a front matter with a backslash in it as another language.
    return text.replace("\\", "/").replace("<", "‹").replace(">", "›")


def title(headline: str, suffix: str) -> str:
    """The headline with the site's name, or as much as a result shows."""
    whole = headline + suffix
    if len(whole) <= TITLE_MOST:
        return whole
    if len(headline) <= TITLE_MOST:
        return headline
    first = re.split(r": | — ", headline)[0]
    if len(first) >= FIRST_PART_LEAST and len(first + suffix) <= TITLE_MOST:
        return first + suffix
    return shortened(headline, TITLE_MOST)


def shortened(text: str, most: int) -> str:
    """The text up to a whole word, with an ellipsis when it goes on."""
    if len(text) <= most:
        return text
    return text[: most - 1].rsplit(" ", 1)[0].rstrip(",;:.") + "…"


def paragraphs(body: str) -> list[str]:
    """The paragraphs of a page that are prose, as plain words."""
    blocks = re.split(r"\n\s*\n", FENCED.sub("", body))
    return [plain(block) for block in blocks if block.strip() and not NOT_PROSE.match(block)]


def description(headline: str, lead: str, body: str, parts: list[str], what: str) -> str:
    """What the page says first; then its next words, or what it covers."""
    said = ""
    # The status of a decision, or a line that only leads to a list, says
    # nothing to somebody who has not opened the page.
    for more in [plain(lead), *paragraphs(body)]:
        if len(said) >= DESCRIPTION_LEAST:
            break
        if more and not more.endswith(":") and not STATUS.match(more):
            said = f"{said} {more}".strip()
    if len(said) < DESCRIPTION_LEAST and parts:
        said = f"{said or headline + '.'} Covers {', '.join(plain(part) for part in parts[:5])}."
    if len(said) < DESCRIPTION_LEAST:
        said = f"{(said or headline).rstrip('.')}. A page of {what} for macOS, Linux, WSL and PowerShell."
    return shortened(said, DESCRIPTION_MOST)


def dates(repo: Path) -> dict[str, tuple[str, str]]:
    """When each file of docs/ was first and last committed, as ISO dates."""
    command = ["git", "log", "--format=@%cs", "--name-only", "--no-renames", "--", "docs"]
    try:
        log = subprocess.run(command, capture_output=True, text=True, check=True, cwd=repo).stdout
    except (OSError, subprocess.CalledProcessError):
        return {}
    found: dict[str, tuple[str, str]] = {}
    day = ""
    for line in log.splitlines():
        if line.startswith("@"):
            day = line[1:]
        elif line:
            found[line] = (day, found.get(line, (day, day))[1])
    return found


def dates_of(known: dict[str, tuple[str, str]], name: str) -> tuple[str, str]:
    """The dates of a file; today for one that is not committed yet."""
    today = date.today().isoformat()
    return known.get(name, (today, today))


def questions(body: str) -> list[tuple[str, str]]:
    """The questions of a page that are headings, each with its first paragraph."""
    found = []
    for asked, answer in QUESTION.findall(body):
        said = paragraphs(answer)
        if said:
            found.append((plain(asked), said[0]))
    return found


def structured(url: str, headline: str, about: str, day: tuple[str, str], trail: list[tuple[str, str]], asked: list[tuple[str, str]], author: str) -> str:
    """The article, the way to it, and its questions, as a script element.

    `trail` is the way from the home page, each a name and an address.
    `author` is the id of the person that the theme's own data describes.
    """
    person = {"@id": author}
    graph: list[dict] = [
        {
            "@type": "TechArticle",
            "@id": f"{url}#article",
            "headline": shortened(plain(headline), 110),
            "description": about,
            "url": url,
            "inLanguage": "en-GB",
            "datePublished": day[0],
            "dateModified": day[1],
            "author": person,
            "publisher": person,
            "mainEntityOfPage": {"@id": f"{url}#webpage"},
        },
        {
            "@type": "BreadcrumbList",
            "@id": f"{url}#breadcrumb",
            "itemListElement": [
                {"@type": "ListItem", "position": place, "name": plain(name), "item": where} for place, (name, where) in enumerate(trail, 1)
            ],
        },
    ]
    if asked:
        graph.append(
            {
                "@type": "FAQPage",
                "@id": f"{url}#questions",
                "mainEntity": [{"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in asked],
            }
        )
    data = json.dumps({"@context": "https://schema.org", "@graph": graph}, ensure_ascii=False)
    return f'<script type="application/ld+json">{data}</script>'


def byline(author: str, about_url: str, how_url: str, day: tuple[str, str]) -> str:
    """Who wrote the page, when it changed, and how the pages are made."""
    return (
        f'<p class="byline">By <a href="{html.escape(about_url)}" rel="author">{html.escape(author)}</a>. '
        f'Updated <time datetime="{day[1]}">{day[1]}</time>. '
        f'<a href="{html.escape(how_url)}">How these pages are written and checked</a></p>'
    )
