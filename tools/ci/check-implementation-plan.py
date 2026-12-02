#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check docs/IMPLEMENTATION-PLAN.md is present and in date (WP-D1).

The plan's source of truth is the file in the repository; the claude.ai
artifact renders it. The file must carry the template's title and its
"As of" and "Next review" fields, "As of" must not be after today, and
"Next review" must not be before it: a plan past its review date is
re-verified before anyone acts on it.

Exit 0 when the plan passes, 1 with one line per problem otherwise.
"""

from __future__ import annotations

import argparse
import datetime as dt
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TITLE = "# dotfiles Implementation Plan"
DATE = re.compile(r"\d{4}-\d{2}-\d{2}")


def field(text: str, name: str) -> dt.date | None:
    """The first ISO date in the plan's `| <name> | ... |` row, if any."""
    row = re.search(rf"^\|\s*{re.escape(name)}\s*\|(.*)\|\s*$", text, re.M)
    found = DATE.search(row.group(1)) if row else None
    return dt.date.fromisoformat(found.group(0)) if found else None


def problems(path: Path, today: dt.date) -> list[str]:
    """Every reason the plan at <path> fails, empty when it passes."""
    if not path.is_file():
        return [f"{path}: missing (the plan's source of truth, WP-D1)"]
    text = path.read_text(encoding="utf-8")
    found = []
    if TITLE not in text.splitlines():
        found.append(f"{path}: no '{TITLE}' heading")
    as_of, review = field(text, "As of"), field(text, "Next review")
    if as_of is None:
        found.append(f"{path}: no 'As of' date")
    elif as_of > today:
        found.append(f"{path}: 'As of' {as_of} is after today ({today})")
    if review is None:
        found.append(f"{path}: no 'Next review' date")
    elif review < today:
        found.append(f"{path}: 'Next review' {review} has passed: re-verify the plan and set a new date")
    return found


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--file", type=Path, default=ROOT / "docs/IMPLEMENTATION-PLAN.md")
    parser.add_argument("--today", type=dt.date.fromisoformat, default=dt.datetime.now(dt.timezone.utc).date())
    args = parser.parse_args(argv)
    found = problems(args.file, args.today)
    for line in found:
        print(line, file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
