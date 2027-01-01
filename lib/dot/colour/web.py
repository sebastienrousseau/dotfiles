# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The colours of the websites and of the manual: those of a Beonux.

The sites are the Opensource theme of ssg, as published. Its stylesheet is in
layers, so a stylesheet of the site wins without a word in the theme: this
writes that stylesheet, with the theme's own names for the colours.
"""

from __future__ import annotations

from pathlib import Path

from . import maths, system

SITE = Path("docs/site/layouts/dot-colours.css")
MANUAL = Path("tools/docs/manual/colours.css")
# What a link does under the pointer, and the lightness and most colour of the
# block behind a mark (CIELAB).
HOVER = 7.0
SOFT = {"dark": (17.0, 18.0), "light": (88.0, 12.0)}
# The least contrast of the border of a control, above the 3:1 of WCAG.
EDGE = 4.5
INKS = ("ink", "ink-soft", "ink-muted", "accent", "accent-hover")
GROUNDS = ("bg", "bg-soft", "surface", "surface-soft")
STAGE_INKS = ("orange", "orange-hover", "stone", "paper", "stage-link")
STAGE_GROUNDS = ("charcoal", "stage-raised", "stage-deep")
# The grounds of the manual, which has greys of its own.
MANUAL_GROUNDS = {"dark": ("#000000", "#1d1d1f"), "light": ("#ffffff", "#f5f5f7")}


def _further(colour: str, mode: str, grounds: list[str]) -> str:
    """The colour one step away from the ground, for the pointer."""
    lightness, a, b = maths.lab(maths.hex_rgb(colour))
    step = lightness + HOVER if mode == "dark" else lightness - HOVER
    return maths.legible(maths.rgb_hex(maths.rgb_of(step, a, b)), grounds)


def page(mode: str) -> dict[str, str]:
    """The words of the theme that differ in light and in dark."""
    beonux, web = system.COLOURS["beonux"][mode], system.COLOURS["web"][mode]
    grounds = {"bg": beonux["BG"], "bg-soft": web["band"], "surface": beonux["RAISED"], "surface-soft": web["sunken"]}
    accent = maths.legible(beonux["ACCENT"], [*grounds.values()])
    soft = maths.tint(accent, *SOFT[mode])
    return {
        **grounds,
        "ink": web["ink"],
        "ink-soft": web["ink_soft"],
        "ink-muted": beonux["QUIET"],
        "accent": accent,
        "accent-hover": _further(accent, mode, [*grounds.values()]),
        "accent-ink": beonux["BG"] if mode == "dark" else beonux["RAISED"],
        "accent-soft": soft,
        "on-accent-soft": maths.legible(accent, [soft]),
        "line": web["edge"],
        "line-soft": web["rule"],
        "focus": accent,
        "stage-card": system.COLOURS["beonux"]["dark"]["RAISED" if mode == "dark" else "BG"],
    }


def stage() -> dict[str, str]:
    """The words for the dark ground, which is the same in both."""
    beonux, web, own = (system.COLOURS["beonux"]["dark"], system.COLOURS["web"]["dark"], system.COLOURS["web"]["stage"])
    return {
        "charcoal": beonux["BG"],
        "orange": beonux["ACCENT"],
        "orange-hover": _further(beonux["ACCENT"], "dark", [beonux["BG"]]),
        "stone": web["ink_soft"],
        "paper": web["ink"],
        "stage-raised": beonux["RAISED"],
        "stage-line": own["line"],
        "stage-link": beonux["ACCENT"],
        "stage-deep": own["deep"],
    }


def pairs() -> list[tuple[str, str, str, float]]:
    """What stands on what: its name, both colours, and the least contrast."""
    found = []
    for mode in ("light", "dark"):
        of = page(mode)
        found += [(f"{mode} {ink} on {ground}", of[ink], of[ground], maths.MIN_RATIO) for ink in INKS for ground in GROUNDS]
        found += [(f"{mode} accent-ink on {on}", of["accent-ink"], of[on], maths.MIN_RATIO) for on in ("accent", "accent-hover")]
        found.append((f"{mode} on-accent-soft", of["on-accent-soft"], of["accent-soft"], maths.MIN_RATIO))
        found += [(f"{mode} {key} on {ground}", of[key], of[ground], EDGE) for key in ("line", "focus") for ground in GROUNDS]
        for key in ("link", "link-hover"):
            found += [(f"manual {mode} {key}", manual_words(mode)[key], ground, maths.MIN_RATIO) for ground in MANUAL_GROUNDS[mode]]
    on = {**stage(), "stage-card": page("dark")["stage-card"]}
    found += [(f"stage {ink} on {ground}", on[ink], on[ground], maths.MIN_RATIO) for ink in STAGE_INKS for ground in (*STAGE_GROUNDS, "stage-card")]
    return found


def faults() -> list[str]:
    """What cannot be read on a page."""
    found = []
    for name, ink, ground, least in pairs():
        got = maths.contrast(maths.hex_rgb(ink), maths.hex_rgb(ground))
        if got < least:
            found.append(f"web: {name} is {got:.2f}:1")
    return found


def _rule(selector: str, words: dict[str, str], indent: str = "") -> str:
    body = "".join(f"{indent}  --{key}: {value};\n" for key, value in words.items())
    return f"{indent}{selector} {{\n{body}{indent}}}\n"


def _glow(selector: str, shape: str, share: int, rest: str = "") -> str:
    red, green, blue = maths.hex_rgb(stage()["orange"])
    of = f"rgb({red} {green} {blue} / "
    return f"  {selector} {{ background: radial-gradient({shape}, {of}{share}%), {of}0%)){rest}; }}\n"


def site(head: str) -> str:
    """For the sites, which have a switch for light and dark. Print keeps its own."""
    dark = _rule(':root:not([data-theme="light"])', page("dark"), "    ")
    return (
        f"/* {head} */\n@media screen {{\n"
        + _rule(':root,\n  :root[data-theme="light"]', {**page("light"), **stage()}, "  ")
        + f"  @media (prefers-color-scheme: dark) {{\n{dark}  }}\n"
        + _rule(':root[data-theme="dark"]', page("dark"), "  ")
        + "  /* The accent of the dark ground is too light for a line on a light one. */\n"
        + "  .os-edition-main, .os-stat-warn { border-color: var(--accent); }\n"
        + "  .os-stat-warn { box-shadow: inset 3px 0 0 var(--accent); }\n"
        + _glow(".os-stage-glow", "closest-side", 38)
        + _glow(".os-closing-glow", "farthest-side at 50% 100%", 24, " 50% 100% / 100% 70% no-repeat")
        + "}\n"
    )


def manual_words(mode: str) -> dict[str, str]:
    """The words of the manual's stylesheet."""
    beonux, grounds = system.COLOURS["beonux"], [*MANUAL_GROUNDS[mode]]
    link = maths.legible(beonux[mode]["ACCENT"], grounds)
    further = _further(link, mode, grounds)
    return {
        "link": link,
        "link-hover": further,
        "focus-ring": link,
        "brand": link,
        "brand-hover": further,
        "brand-text": system.BLACK if mode == "dark" else system.WHITE,
    }


def manual(head: str) -> str:
    """For the manual, which follows the system."""
    dark = _rule(":root", manual_words("dark"), "  ")
    return f"/* {head} */\n{_rule(':root', manual_words('light'))}@media (prefers-color-scheme: dark) {{\n{dark}}}\n"
