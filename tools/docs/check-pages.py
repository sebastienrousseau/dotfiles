#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Hold every page of a built site to what docs/site/PUBLISHING.md asks.

A page has a title and a description of its own, in the length that a search
result shows; one h1, and headings that skip no level; its own address as the
canonical one, and nothing that hides it from a search engine; an author;
structured data that can be read; a text and a size for each image; and links
whose words say where they go. A new page has an address in small letters with
hyphens.

What was there before is in a list, by page: paragraphs of more than five
sentences, and addresses in capitals. The list may only shrink.

Usage: check-pages.py SITE [--known FILE [--update]]
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import defaultdict
from collections.abc import Iterator
from html.parser import HTMLParser
from pathlib import Path

TITLE = (10, 65)
DESCRIPTION = (70, 160)
MOST_SENTENCES = 5
SAYS_NOTHING = frozenset(["click here", "here", "learn more", "link", "more", "read more", "this", "this page"])
SENTENCE_END = re.compile(r"[.!?](?=\s+[A-Z“])")
CAPITALS = re.compile(r"[A-Z_]")
TEXTS = frozenset(["title", "h1", "h2", "h3", "h4", "h5", "h6", "p", "a"])


class Page(HTMLParser):
    """What the check needs to know of one page."""

    def __init__(self, text: str) -> None:
        super().__init__()
        self.meta: dict[str, str] = {}
        self.canonical = ""
        self.refresh = False
        self.images: list[dict[str, str | None]] = []
        self.texts: dict[str, list[str]] = defaultdict(list)
        self.headings: list[int] = []
        self.data: list[str] = []
        self._open: list[tuple[str, list[str]]] = []
        self.feed(text)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        of = dict(attrs)
        if tag == "meta":
            self.meta[of.get("name") or ""] = of.get("content") or ""
            self.refresh = self.refresh or of.get("http-equiv") == "refresh"
        elif tag == "link" and of.get("rel") == "canonical":
            self.canonical = of.get("href") or ""
        elif tag == "img":
            self.images.append(of)
            self.handle_data(of.get("alt") or "")
        elif tag in TEXTS or (tag == "script" and of.get("type") == "application/ld+json"):
            self._open.append((tag, [of.get("aria-label") or ""]))

    def handle_data(self, data: str) -> None:
        for _, said in self._open:
            said.append(data)

    def handle_endtag(self, tag: str) -> None:
        if not any(name == tag for name, _ in self._open):
            return
        while self._open:
            name, said = self._open.pop()
            text = " ".join("".join(said).split())
            if name == "script":
                self.data.append(text)
            else:
                self.texts[name].append(text)
            if re.fullmatch(r"h[1-6]", name):
                self.headings.append(int(name[1]))
            if name == tag:
                return


def of_length(what: str, text: str, least_most: tuple[int, int]) -> Iterator[str]:
    """A text that is too short or too long for a search result."""
    if not least_most[0] <= len(text) <= least_most[1]:
        yield f"its {what} has {len(text)} letters, not {least_most[0]} to {least_most[1]}: {text[:60]}"


def faults_of_headings(page: Page) -> Iterator[str]:
    """Not one h1, or a level left out."""
    if (count := page.headings.count(1)) != 1:
        yield f"it has {count} h1 headings, not one"
    for before, after in zip(page.headings, page.headings[1:]):
        if after > before + 1:
            yield f"an h{after} follows an h{before}"
            return


def faults_of_search(page: Page, url: str) -> Iterator[str]:
    """What a search engine is told."""
    title = (page.texts["title"] or [""])[0]
    yield from of_length("title", title, TITLE)
    yield from of_length("description", page.meta.get("description", ""), DESCRIPTION)
    if not page.canonical.endswith(url) or not page.canonical.startswith("https://"):
        yield f"its canonical address is {page.canonical or 'missing'}"
    if not page.meta.get("author"):
        yield "it names no author"
    for data in page.data:
        try:
            json.loads(data)
        except ValueError as fault:
            yield f"its structured data cannot be read: {fault}"


def faults_of_content(page: Page) -> Iterator[str]:
    """Images without a text or a size, and links that say nothing."""
    for image in page.images:
        if "alt" not in image or not image.get("width") or not image.get("height"):
            yield f"an image has no alt, width or height: {image.get('src')}"
    yield from (f'a link says only "{said}"' for said in page.texts["a"] if said.lower().strip(" .→") in SAYS_NOTHING)


def long_paragraphs(page: Page) -> int:
    """How many paragraphs have more sentences than one can scan."""
    return sum(len(SENTENCE_END.findall(said)) >= MOST_SENTENCES for said in page.texts["p"])


def pages_of(site: Path) -> dict[str, Page]:
    """The pages that a search engine is to have, by address."""
    found = {}
    for file in sorted(site.rglob("index.html")):
        page = Page(file.read_text(encoding="utf-8"))
        if not page.refresh and "noindex" not in page.meta.get("robots", ""):
            found["/" + file.relative_to(site).as_posix().removesuffix("index.html")] = page
    return found


def twice(pages: dict[str, Page]) -> Iterator[str]:
    """Pages that a search result would show alike."""
    for what in ("title", "description"):
        alike = defaultdict(list)
        for url, page in pages.items():
            alike[(page.texts["title"] or [""])[0] if what == "title" else page.meta.get("description", "")].append(url)
        yield from (f"{', '.join(urls)}: the same {what}: {said[:60]}" for said, urls in alike.items() if len(urls) > 1)


def debt_of(pages: dict[str, Page]) -> dict[str, dict[str, int]]:
    """What the list of known pages holds."""
    paragraphs = {url: count for url, page in pages.items() if (count := long_paragraphs(page))}
    return {"long_paragraphs": paragraphs, "capitals": {url: 1 for url in pages if CAPITALS.search(url)}}


def new_debt(pages: dict[str, Page], now: dict[str, dict[str, int]], known: dict[str, dict[str, int]]) -> Iterator[str]:
    """What is more than the list says, and what the list says too much."""
    said = {"long_paragraphs": "paragraphs of more than five sentences", "capitals": "an address with capitals or _"}
    for kind, words in said.items():
        old = known.get(kind, {})
        yield from (f"{url}: it has {words}: {n}, not {old.get(url, 0)}" for url, n in now[kind].items() if n > old.get(url, 0))
        better = [url for url, n in old.items() if url in pages and now[kind].get(url, 0) < n]
        yield from (f"{url}: it is better than the list says ({words}); run with --update" for url in better)


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n\n")[0])
    parser.add_argument("site", type=Path)
    parser.add_argument("--known", type=Path)
    parser.add_argument("--update", action="store_true")
    asked = parser.parse_args(argv)
    pages = pages_of(asked.site)
    faults = [f"{url}: {fault}" for url, page in pages.items() for fault in (*faults_of_headings(page), *faults_of_search(page, url), *faults_of_content(page))]
    faults += twice(pages)
    now = debt_of(pages)
    if asked.known and asked.update:
        asked.known.write_text(json.dumps(now, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    known = json.loads(asked.known.read_text(encoding="utf-8")) if asked.known else {}
    faults += new_debt(pages, now, known)
    for fault in faults:
        print(f"pages: {fault}", file=sys.stderr)
    if not faults and pages:
        print(f"pages: {len(pages)} pages are ready for readers and for search engines")
    return 0 if pages and not faults else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
