#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Run one ssg build with its warnings denied.

Usage: ssg-build.py SSG WORK_DIR   (reads WORK_DIR/ssg.toml, output in WORK_DIR/out)

ssg prints its warnings only with --verbose and exits 0 whatever it found.
This runs the build verbosely, fails on any warning that is not listed in
FALSE_WARNINGS or FALSE_FINDINGS, and prints nothing else. Both lists name
messages checked by hand to be wrong, each with the reason; a real warning
is fixed in the page, never listed here.

Exit codes: 0 no warnings; 1 a warning; 64 usage; else ssg's own code.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

WARNING = re.compile(r"^\[(?:WARN|ERROR) [^\]]*\] ?(.*)")

FALSE_WARNINGS = (
    # finalize-site.py deletes the news sitemap: these pages are not news.
    re.compile(r"news_sitemap: field 'news_publication_date' could not parse date \"\""),
    # Any line of a page that holds "..": a relative link, "cd ../..", an ellipsis.
    re.compile(r"Potential path traversal detected: "),
    # The link's text is an image with an alt text, which is discernible.
    re.compile(r"\[a11y\] security/SCORECARD/index\.html . \[2\.4\.4\] <a> has no discernible text: href=https://scorecard\.dev/"),
    # The two summary lines: each finding is judged by itself, the a11y ones
    # above and the quality gate's in its report (FALSE_FINDINGS).
    re.compile(r"\[a11y\] \d+ issue\(s\) across \d+ page\(s\)"),
    re.compile(r"\[audit\] Quality Gate: \d+/\d+ pillars passed"),
)

FALSE_FINDINGS = (
    # Compared before ssg minifies the script. finalize-site.py checks every
    # integrity hash against the file that is published.
    re.compile(r": SRI mismatch for /theme-init\.[0-9a-f]+\.js$"),
    # The article quotes HTML in its code samples.
    re.compile(r"^articles/2026-07-05-custom-mkdocs-material-dark-theme/index\.html: Escaped HTML entities"),
)


def unexpected(lines: list[str], known: tuple[re.Pattern[str], ...]) -> list[str]:
    return [line for line in lines if not any(k.search(line) for k in known)]


def findings(report: Path) -> list[str]:
    """Every issue of ssg's quality gate report."""
    if not report.is_file():
        return []
    pillars = json.loads(report.read_text(encoding="utf-8"))["pillars"]
    return [issue for name in sorted(pillars) for issue in pillars[name]["issues"]]


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__, file=sys.stderr)
        return 64
    ssg, work = argv[0], Path(argv[1])
    run = subprocess.run(
        [ssg, "build", "-f", str(work / "ssg.toml"), "--verbose"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8", errors="replace", check=False,
    )
    if run.returncode:
        sys.stderr.write(run.stdout)
        return run.returncode
    warnings = [m.group(1) for m in map(WARNING.match, run.stdout.splitlines()) if m]
    problems = unexpected(warnings, FALSE_WARNINGS)
    problems += unexpected(findings(work / "out/quality-gate-report.json"), FALSE_FINDINGS)
    for p in problems:
        print(f"ssg-build: warning: {p}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
