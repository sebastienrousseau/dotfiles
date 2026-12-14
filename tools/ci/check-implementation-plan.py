#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check docs/IMPLEMENTATION-PLAN.md is present, in date, and follows the 14-section standard (P0.7).

The plan's source of truth is the file in the repository; the claude.ai
artifact renders it. The file must carry the `# dotfiles - Plan` title,
all 14 numbered headings, and its "As of" and "Next review" dates,
where "As of" is not after today and "Next review" is not before today.

Exit 0 when the plan passes, 1 with one line per problem otherwise.
"""

from __future__ import annotations

import argparse
import datetime as dt
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TITLE = "# dotfiles - Plan"
DATE = re.compile(r"\d{4}-\d{2}-\d{2}")
REQUIRED_HEADINGS = (
    "## 1. Status",
    "## 2. Decisions",
    "## 3. Snapshot",
    "## 4. Commercial Lens",
    "## 5. Scored Audit",
    "## 6. Findings",
    "## 7. The Plan",
    "## 8. Risks and Trade-offs",
    "## 9. Not to Build",
    "## 10. Definition of Done",
    "## 11. Method and Evidence",
    "## 12. Family Members",
    "## 13. Sources",
    "## 14. Plan History",
)


def field(text: str, name: str) -> dt.date | None:
    """The first ISO date in a `| <name> | ... |` table row or inline `**<name>** ...` field."""
    row = re.search(rf"^\|\s*{re.escape(name)}\s*\|(.*)\|\s*$", text, re.M)
    if row:
        found = DATE.search(row.group(1))
        if found:
            return dt.date.fromisoformat(found.group(0))
    inline = re.search(rf"\*\*{re.escape(name)}\*\*\s+([^\n·|]+)", text)
    if inline:
        found = DATE.search(inline.group(1))
        if found:
            return dt.date.fromisoformat(found.group(0))
    return None


def problems(path: Path, today: dt.date) -> list[str]:
    """Every reason the plan at <path> fails, empty when it passes."""
    if not path.is_file():
        return [f"{path}: missing (the plan's source of truth, WP-D1)"]
    text = path.read_text(encoding="utf-8")
    lines = set(text.splitlines())
    found = []
    if TITLE not in lines:
        found.append(f"{path}: no '{TITLE}' heading")
    for heading in REQUIRED_HEADINGS:
        if heading not in lines:
            found.append(f"{path}: missing required heading '{heading}'")
    as_of, review = field(text, "As of"), field(text, "Next review")
    if as_of is None:
        found.append(f"{path}: no 'As of' date")
    elif as_of > today:
        found.append(f"{path}: 'As of' {as_of} is after today ({today})")
    if review is None:
        found.append(f"{path}: no 'Next review' date")
    elif review < today:
        found.append(
            f"{path}: 'Next review' {review} has passed: re-verify the plan and set a new date"
        )
    return found


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--file", type=Path, default=ROOT / "docs/IMPLEMENTATION-PLAN.md"
    )
    parser.add_argument(
        "--today",
        type=dt.date.fromisoformat,
        default=dt.datetime.now(dt.timezone.utc).date(),
    )
    args = parser.parse_args(argv)
    found = problems(args.file, args.today)
    for line in found:
        print(line, file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
