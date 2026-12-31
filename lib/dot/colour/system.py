# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Apple's system colours (colours.toml), as text and as blocks at 7:1.

Per colour and use:
  1. Apple's Default value for the mode, if it reaches 7:1;
  2. else Apple's Increased contrast value, if that does;
  3. else the Increased contrast hue, moved only in lightness until 7:1.

Light mode almost always needs step 3 for text: none of the 12 colours, in
either variant, reaches 7:1 on a light background (Default blue on white is
3.52:1). Dark mode reaches 7:1 exactly or via Increased contrast for every
colour as a block, and for 11 of 12 as text.
"""

from __future__ import annotations

import functools
import tomllib
from pathlib import Path

from . import maths

COLOURS = tomllib.loads((Path(__file__).parent / "colours.toml").read_text(encoding="utf-8"))
KINDS = ("light", "dark", "light_contrast", "dark_contrast")
# name: (Default light, Default dark, Increased contrast light, Increased contrast dark)
SYSTEM = {name: tuple(row[kind] for kind in KINDS) for name, row in COLOURS["system"].items()}
BLACK, WHITE = "#000000", "#ffffff"


def variants(name: str, dark: bool) -> tuple[str, str]:
    """(Default, Increased contrast) for the mode."""
    default_l, default_d, ic_l, ic_d = SYSTEM[name]
    return (default_d, ic_d) if dark else (default_l, ic_l)


def text(
    name: str, dark: bool, surfaces: list[str], xterm_bg: str | None = None
) -> str:
    """The Apple colour `name` as text reading 7:1 on every surface."""
    for value in variants(name, dark):
        if maths.legible(value, surfaces, xterm_bg) == value:
            return value
    return maths.legible(variants(name, dark)[1], surfaces, xterm_bg)


@functools.cache
def block(
    name: str, dark: bool, label: str | None = None, ratio: float = maths.MIN_RATIO
) -> tuple[str, str]:
    """The Apple colour `name` as a block, and a label reading `ratio` on it.

    With `label` fixed the block adapts to it; otherwise black or white
    (the stronger one), whichever lets the block stay closest to Apple's value.
    """
    labels = [label] if label else [BLACK, WHITE]
    for value in variants(name, dark):
        passing = [
            (maths.contrast(maths.hex_rgb(value), maths.hex_rgb(lab)), lab)
            for lab in labels
            if maths.contrast(maths.hex_rgb(value), maths.hex_rgb(lab)) >= ratio
        ]
        if passing:
            return value, max(passing)[1]
    default, ic = variants(name, dark)
    moved = [(maths.legible(ic, [lab]), lab) for lab in labels]
    return min(moved, key=lambda pair: maths.distance(pair[0], default))
