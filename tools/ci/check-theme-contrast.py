#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""WCAG 2.2 relative-luminance contrast validator for theme palettes (P2.19).

Computes exact sRGB -> linear luminance and contrast ratio (L1+0.05)/(L2+0.05)
for foreground/background hex pairs in palette JSON files. Zero third-party deps.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys

HEX_RE = re.compile(r"^#?([0-9a-fA-F]{6})$")


def _channel(val: int) -> float:
    s = val / 255.0
    return s / 12.92 if s <= 0.04045 else ((s + 0.055) / 1.055) ** 2.4


def relative_luminance(hex_color: str) -> float:
    m = HEX_RE.match(hex_color.strip())
    if not m:
        raise ValueError(f"invalid hex color: {hex_color!r}")
    h = m.group(1)
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    return 0.2126 * _channel(r) + 0.7152 * _channel(g) + 0.0722 * _channel(b)


def contrast_ratio(fg: str, bg: str) -> float:
    l1, l2 = relative_luminance(fg), relative_luminance(bg)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)


def check_palette(path: pathlib.Path, min_ratio: float) -> list[str]:
    data = json.loads(path.read_text(encoding="utf-8"))
    pairs = data.get("pairs", [])
    errors: list[str] = []
    if not pairs:
        return [f"{path}: no color pairs found"]
    for pair in pairs:
        name = pair.get("name", "unnamed")
        ratio = contrast_ratio(pair["fg"], pair["bg"])
        target = float(pair.get("min_ratio", min_ratio))
        if ratio < target:
            errors.append(f"{path}: pair '{name}' ({pair['fg']} on {pair['bg']}) ratio {ratio:.2f}:1 < {target:.1f}:1")
    return errors


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Validate WCAG 2.2 contrast ratios for palette JSON files.")
    ap.add_argument("palettes", nargs="+", help="Palette JSON file(s) with {'pairs': [{'name','fg','bg'}]}")
    ap.add_argument("--min-ratio", type=float, default=4.5, help="Minimum WCAG 2.2 contrast ratio (default: 4.5 AA)")
    args = ap.parse_args(argv)

    all_errors: list[str] = []
    for p in args.palettes:
        all_errors.extend(check_palette(pathlib.Path(p), args.min_ratio))
    if all_errors:
        for e in all_errors:
            print(f"check-theme-contrast: {e}", file=sys.stderr)
        return 1
    print(f"check-theme-contrast: OK ({len(args.palettes)} palette(s), floor={args.min_ratio:.1f}:1)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
