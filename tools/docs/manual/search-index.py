#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Print the manual's client-side search index as JSON.

Usage: search-index.py SOURCE_DIR

One entry per section of every Markdown file: its page, the page's title, the
section's heading and the first 500 characters of its text.
"""

import json
import os
import sys


def markdown_files(source_dir):
    """Every Markdown file under source_dir, sorted by path."""
    return sorted(
        os.path.join(folder, name)
        for folder, _, names in os.walk(source_dir)
        for name in names
        if name.endswith(".md")
    )


def heading(line):
    """The text of a second or third level heading, else None."""
    for mark in ("## ", "### "):
        if line.startswith(mark):
            return line[len(mark) :].strip()
    return None


def sections(lines, title):
    """Yield (heading, text lines) for each section that has text."""
    name, text = title, []
    for line in lines:
        found = heading(line)
        if found is not None:
            if text:
                yield name, text
            name, text = found, []
        elif line.strip() and not line.startswith("#"):
            text.append(line.strip())
    if text:
        yield name, text


def entries(path, source_dir):
    """The index entries of one file."""
    with open(path) as handle:
        lines = handle.readlines()
    title = next((line[2:].strip() for line in lines if line.startswith("# ")), "")
    page = os.path.relpath(path, source_dir).replace(".md", ".html")
    return [
        {"file": page, "title": title, "section": name, "text": " ".join(text)[:500]}
        for name, text in sections(lines, title)
    ]


def main():
    """Print the index of the folder given on the command line."""
    source_dir = sys.argv[1]
    index = []
    for path in markdown_files(source_dir):
        index += entries(path, source_dir)
    print(json.dumps(index))


if __name__ == "__main__":
    main()
