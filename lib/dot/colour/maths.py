# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The maths of colour: contrast (WCAG 2.2), CIELAB, and text that can be read.

The one copy of it. No colour is named here (colours.toml has them), and
nothing here knows what a theme is.
"""

from __future__ import annotations

import functools
import math

MIN_RATIO = 7.0
XTERM_MIN_RATIO = 4.5

RGB = tuple[int, int, int]
WHITE: RGB = (255, 255, 255)
BLACK: RGB = (0, 0, 0)
_WHITE = (0.95047, 1.0, 1.08883)
_XTERM_LEVELS = (0, 95, 135, 175, 215, 255)
XTERM_256 = (
    (
        (0, 0, 0), (128, 0, 0), (0, 128, 0), (128, 128, 0),
        (0, 0, 128), (128, 0, 128), (0, 128, 128), (192, 192, 192),
        (128, 128, 128), (255, 0, 0), (0, 255, 0), (255, 255, 0),
        (0, 0, 255), (255, 0, 255), (0, 255, 255), (255, 255, 255),
    )
    + tuple((r, g, b) for r in _XTERM_LEVELS for g in _XTERM_LEVELS for b in _XTERM_LEVELS)
    + tuple((8 + 10 * i,) * 3 for i in range(24))
)  # fmt: skip


def hex_rgb(value: str) -> RGB:
    return tuple(int(value[i : i + 2], 16) for i in (1, 3, 5))


def rgb_hex(rgb: RGB) -> str:
    return "#{:02x}{:02x}{:02x}".format(*rgb)


def _linear(c: float) -> float:
    c /= 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _gamma(c: float) -> int:
    c = max(0.0, min(1.0, c))
    c = c * 12.92 if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055
    return round(c * 255)


def luminance(rgb: RGB) -> float:
    r, g, b = (_linear(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(left: RGB, right: RGB) -> float:
    high, low = sorted((luminance(left), luminance(right)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def lab(rgb: RGB) -> tuple[float, float, float]:
    r, g, b = (_linear(c) for c in rgb)
    xyz = (
        0.4124564 * r + 0.3575761 * g + 0.1804375 * b,
        0.2126729 * r + 0.7151522 * g + 0.0721750 * b,
        0.0193339 * r + 0.1191920 * g + 0.9503041 * b,
    )
    fx, fy, fz = (
        t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
        for t in (v / w for v, w in zip(xyz, _WHITE, strict=True))
    )
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def rgb_of(lightness: float, a: float, b: float) -> RGB:
    fy = (lightness + 16) / 116
    fs = (fy + a / 500, fy, fy - b / 200)
    x, y, z = (
        (f**3 if f**3 > 0.008856 else (f - 16 / 116) / 7.787) * w
        for f, w in zip(fs, _WHITE, strict=True)
    )
    return (
        _gamma(3.2404542 * x - 1.5371385 * y - 0.4985314 * z),
        _gamma(-0.9692660 * x + 1.8760108 * y + 0.0415560 * z),
        _gamma(0.0556434 * x - 0.2040259 * y + 1.0572252 * z),
    )


@functools.cache
def nearest_xterm(rgb: RGB) -> RGB:
    return min(XTERM_256, key=lambda c: sum((c[i] - rgb[i]) ** 2 for i in range(3)))


def passes(rgb: RGB, surfaces: list[RGB], xterm_bg: RGB | None) -> bool:
    if any(contrast(rgb, s) < MIN_RATIO for s in surfaces):
        return False
    if xterm_bg is None:
        return True
    return contrast(nearest_xterm(rgb), nearest_xterm(xterm_bg)) >= XTERM_MIN_RATIO


def _worst(rgb: RGB, surfaces: list[RGB]) -> float:
    return min(contrast(rgb, s) for s in surfaces)


def _walk(value: str, lighter: bool, done) -> str:
    """Step `value` in CIELAB lightness (hue and chroma kept) until `done`."""
    lightness, a, b = lab(hex_rgb(value))
    for _ in range(200):
        lightness = (
            min(100.0, lightness + 0.5) if lighter else max(0.0, lightness - 0.5)
        )
        candidate = rgb_of(lightness, a, b)
        if done(candidate):
            return rgb_hex(candidate)
    return "#ffffff" if lighter else "#000000"


def legible(value: str, surfaces: list[str], xterm_bg: str | None = None) -> str:
    """Return `value`, or its nearest lightness that reads at 7:1 on `surfaces`.

    The walk goes away from the surfaces: lighter when the text already sits
    above them in luminance, darker when below; the other way when white, or
    black, would not reach 7:1 there. Pure white or black is the last resort,
    and one of them reaches 7:1 on any surface a theme actually uses. On a
    background of your own neither may: then it is the one that reads better.
    """
    rgb = hex_rgb(value)
    backs = [hex_rgb(s) for s in surfaces]
    xbg = hex_rgb(xterm_bg) if xterm_bg else None
    if passes(rgb, backs, xbg):
        return value
    lighter = luminance(rgb) >= max(luminance(s) for s in backs)
    end, other = (WHITE, BLACK) if lighter else (BLACK, WHITE)
    # One that passes always reads better than one that does not: on a surface
    # the contrasts of white and of black multiply to 21, and 7 x 7 is more.
    if not passes(end, backs, xbg) and _worst(other, backs) > _worst(end, backs):
        lighter = not lighter
    return _walk(value, lighter, lambda c: passes(c, backs, xbg))


def beyond(value: str, anchor: str, lighter: bool, step: float) -> str:
    """Keep `value` at least `step` past `anchor`, on the `lighter` side."""
    anchor_lum = luminance(hex_rgb(anchor))

    def done(rgb: RGB) -> bool:
        side = luminance(rgb) > anchor_lum if lighter else luminance(rgb) < anchor_lum
        return side and contrast(rgb, hex_rgb(anchor)) >= step

    return value if done(hex_rgb(value)) else _walk(value, lighter, done)


def distance(left: str, right: str) -> float:
    """How far apart two colours look (CIELAB)."""
    return math.dist(lab(hex_rgb(left)), lab(hex_rgb(right)))


def tint(value: str, lightness: float, chroma_cap: float) -> str:
    """`value`'s hue at a fixed lightness, chroma capped (then gamut-clipped)."""
    _l, a, b = lab(hex_rgb(value))
    chroma = (a * a + b * b) ** 0.5
    scale = min(1.0, chroma_cap / chroma) if chroma else 0.0
    return rgb_hex(rgb_of(lightness, a * scale, b * scale))
