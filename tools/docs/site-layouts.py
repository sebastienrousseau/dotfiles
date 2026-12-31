#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The layouts of a site build: the Opensource theme of ssg, then ours.

The theme (docs/site/themes/opensource) stays byte for byte as published. A
site may win over it with a stylesheet of its own, so ours are added at the
end of the theme's: the colours (`make colours`) and the menu of the
documentation. Our two layouts and the icons lie beside the theme's.

Usage: site-layouts.py FOLDER
"""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

SITE = Path(__file__).resolve().parents[2] / "docs/site"
SHEETS = ("dot-colours.css", "dot-docs.css")


def main(argv: list[str]) -> int:
    if len(argv) != 1:
        print(__doc__, file=sys.stderr)
        return 64
    out, ours = Path(argv[0]), SITE / "layouts"
    shutil.copytree(SITE / "themes/opensource/_layouts", out)
    shutil.copytree(ours, out, dirs_exist_ok=True, ignore=shutil.ignore_patterns(*SHEETS))
    with (out / "styles.css").open("a", encoding="utf-8") as sheet:
        for name in SHEETS:
            sheet.write("\n" + (ours / name).read_text(encoding="utf-8"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
