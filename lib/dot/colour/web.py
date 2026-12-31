# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The accent of the websites and of the manual, as a stylesheet.

It is loaded after the stylesheet of the page, whose words it uses, so the
theme of the site stays as its makers publish it.
"""

from __future__ import annotations

from pathlib import Path

from . import maths, system

SITE = Path("docs/site/themes/lucid/_layouts/dot-colours.css")
MANUAL = Path("tools/docs/manual/colours.css")
# What a link does under the pointer, and the lightness and most colour of the
# block behind the page one is on (CIELAB).
HOVER = 9.0
SOFT = {"dark": (17.0, 18.0), "light": (92.0, 12.0)}


def accent(mode: str) -> dict[str, str]:
    """The accent of a page: as a link, under the pointer, and as a block."""
    grounds = system.COLOURS["web"][mode]
    link = system.text(system.COLOURS["roles"]["ACCENT"], mode == "dark", grounds)
    lightness, a, b = maths.lab(maths.hex_rgb(link))
    further = lightness + HOVER if mode == "dark" else lightness - HOVER
    soft = maths.tint(link, *SOFT[mode])
    return {
        "accent": link,
        "accent-hover": maths.legible(maths.rgb_hex(maths.rgb_of(further, a, b)), grounds),
        "accent-ink": system.BLACK if mode == "dark" else system.WHITE,
        "accent-soft": soft,
        "on-accent-soft": maths.legible(link, [soft]),
        "focus": link,
    }


def pairs(mode: str) -> list[tuple[str, str, str]]:
    """Each text with its ground, and what to call them."""
    colours = accent(mode)
    found = [(key, colours[key], ground) for key in ("accent", "accent-hover") for ground in system.COLOURS["web"][mode]]
    found += [("accent-ink", colours["accent-ink"], colours[key]) for key in ("accent", "accent-hover")]
    return [*found, ("on-accent-soft", colours["on-accent-soft"], colours["accent-soft"])]


def faults() -> list[str]:
    """What cannot be read on a page."""
    return [
        f"web: {mode} {key} {ink} on {ground} is below 7:1"
        for mode in ("light", "dark")
        for key, ink, ground in pairs(mode)
        if maths.contrast(maths.hex_rgb(ink), maths.hex_rgb(ground)) < maths.MIN_RATIO
    ]


def _rule(selector: str, words: dict[str, str], indent: str = "") -> str:
    body = "".join(f"{indent}  --{key}: {value};\n" for key, value in words.items())
    return f"{indent}{selector} {{\n{body}{indent}}}\n"


def site(head: str) -> str:
    """For the theme of the sites, which has a switch for light and dark."""
    dark = _rule(':root:not([data-theme="light"])', accent("dark"), "  ")
    return (
        f"/* {head} */\n"
        + _rule(':root,\n:root[data-theme="light"]', accent("light"))
        + f"@media (prefers-color-scheme: dark) {{\n{dark}}}\n"
        + _rule(':root[data-theme="dark"]', accent("dark"))
    )


def manual(head: str) -> str:
    """For the manual, which follows the system."""

    def words(mode: str) -> dict[str, str]:
        of = accent(mode)
        return {
            "link": of["accent"],
            "link-hover": of["accent-hover"],
            "focus-ring": of["focus"],
            "brand": of["accent"],
            "brand-hover": of["accent-hover"],
            "brand-text": of["accent-ink"],
        }

    dark = _rule(":root", words("dark"), "  ")
    return f"/* {head} */\n{_rule(':root', words('light'))}@media (prefers-color-scheme: dark) {{\n{dark}}}\n"
