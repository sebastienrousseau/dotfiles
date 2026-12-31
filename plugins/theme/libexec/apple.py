# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Apple's system colours in a theme: which slot and role takes which.

The colours and how they reach 7:1 are the colour library's
(lib/dot/colour/system.py). Where a theme uses them:
  term c1-c14      ANSI hues (the terminal content)
  ui accent/secondary/tertiary   the wallpaper's leading colours, snapped to
                   the nearest distinct Apple hue, as blocks under accent_text
  ui error/warning/success/info  pink, orange, green, blue blocks, labelled
                   in ui.status_text (black)
"""

from __future__ import annotations

import copy
import math
from typing import Any

from sdk_colour import maths, system

# ANSI slot -> Apple colour. Normal and bright take different Apple hues so
# they never collapse; c13 is the one repeat, purple one step further out.
ANSI = {
    "c1": "red",
    "c2": "green",
    "c3": "yellow",
    "c4": "blue",
    "c5": "purple",
    "c6": "cyan",
    "c9": "pink",
    "c10": "mint",
    "c11": "orange",
    "c12": "indigo",
    "c13": "purple",
    "c14": "teal",
}
# Error is pink, not red: Apple red and orange merge under protan/deutan
# simulation, and pink/orange/green/blue with black labels are the most
# conventional Apple set that keeps all four apart for colour-blind readers
# in both modes (worst pair dE 31 dark, 12 light; the audit floor is 8).
STATUS = {"error": "pink", "warning": "orange", "success": "green", "info": "blue"}
# Adjacent neutral slots must differ by at least this much to read as steps.
RAMP_STEP = 1.15
LEADS = ("accent", "secondary", "tertiary")
# The 256-colour approximation keeps the audit's 4.5:1 floor (see aaa.py).
SUPPORT_MIN_DE = 18.0


def _hue(value: str) -> float:
    _l, a, b = maths.lab(maths.hex_rgb(value))
    return math.degrees(math.atan2(b, a)) % 360


def nearest(value: str, dark: bool, taken: list[str]) -> list[str]:
    """Apple colour names by hue distance from `value`, skipping `taken`."""
    hue = _hue(value)

    def gap(name: str) -> float:
        diff = abs(_hue(system.variants(name, dark)[0]) - hue) % 360
        return min(diff, 360 - diff)

    return sorted((n for n in system.SYSTEM if n not in taken), key=gap)


def _leads(ui: dict[str, str], dark: bool) -> dict[str, str]:
    """Snap accent/secondary/tertiary to distinct, well-separated Apple hues."""
    chosen: dict[str, str] = {}
    shown: list[str] = []
    # A colour that already IS a resolved Apple block keeps its name: moving
    # lightness to reach 7:1 shifts CIELAB hue (light blue drifts to indigo),
    # so re-snapping by hue alone would flip it on every pass.
    resolved = {system.block(n, dark, ui["accent_text"])[0]: n for n in system.SYSTEM}
    for role in LEADS:
        taken = list(chosen.values())
        known = (
            [resolved[ui[role]]] if resolved.get(ui[role]) not in (None, *taken) else []
        )
        for name in known + nearest(ui[role], dark, taken):
            value, _lab = system.block(name, dark, ui["accent_text"])
            if all(maths.distance(value, other) >= SUPPORT_MIN_DE for other in shown):
                chosen[role] = name
                shown.append(value)
                break
    return chosen


def _ansi(term: dict[str, str], dark: bool) -> None:
    bg = term["bg"]
    for slot, name in ANSI.items():
        term[slot] = system.text(name, dark, [bg], xterm_bg=bg)
    step = maths.beyond(term["c13"], term["c5"], dark, RAMP_STEP)
    term["c13"] = step


def apply(theme: dict[str, Any]) -> dict[str, Any]:
    """Return a copy of `theme` using Apple system colours, AAA-resolved."""
    out = copy.deepcopy(theme)
    term, ui = out["term"], out["ui"]
    dark = out["mode"] == "dark"
    _ansi(term, dark)
    surfaces = [term["bg"], ui["panel"], ui["border"]]
    for role, name in _leads(ui, dark).items():
        ui[role], _lab = system.block(name, dark, ui["accent_text"])
        if f"{role}_on_surface" in ui:
            ui[f"{role}_on_surface"] = system.text(name, dark, surfaces)
    ui["status_text"] = system.BLACK
    for role, name in STATUS.items():
        ui[role], _lab = system.block(name, dark, system.BLACK)
    term["cursor"] = ui["accent"]
    return out
