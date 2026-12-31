#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Enforce WCAG 2.2 AAA (7:1) on every colour a theme paints as text.

One pass, shared by the wallpaper generator (extract-theme.py calls
`enforce` on each theme it emits) and by the committed catalog (run this
file with --write). A colour that already passes is returned unchanged; one
that fails keeps its hue and chroma and moves only in CIELAB lightness, away
from the surfaces it is drawn on, until every pairing reaches 7:1.

Text slots and the surfaces they land on:

  term c1-c6, c9-c14   ANSI hues on bg
  term c8              bright black (comments, autosuggestions) on bg
  term c7, c15         white and bright white on a dark bg
  term c0, c7          black and white on a light bg
  term sel_fg          selected text on sel_bg
  term cursor_text     the glyph under the block cursor
  ui *_on_surface      accent/secondary/tertiary text on bg, panel, border
  ui text_muted        de-emphasised text on bg, panel, border
  ui on_secondary_container   the tmux clock on its tinted block

Extended-palette text greys: term grey0..grey11 replace the half of the
xterm-256 grey ramp that apps draw as text (244-255 on a dark theme, 232-243
on a light one), evenly spaced in lightness from the first grey that reaches
7:1 on bg to the far end of the ramp. Apps pick these slots themselves
(Claude Code's dim text is slot 246, 5.61:1 on a dark bg before this).

Derived roles: secondary_container is always remade from ui.secondary's hue,
a deep tint on a dark theme and a pale one on a light theme, so it follows
the secondary. on_secondary_container is that hue as text, walked to 7:1.

Exempt: c0 on a dark bg and c15 on a light bg. Those are the palette's
background-tone slots (programs paint them as fills, e.g. `tput setab 0`),
and forcing them to 7:1 would invert the neutral ramp. The ramp itself
(c0 < c8 < c7 <= c15 in luminance) is kept: of each adjacent pair, the slot
nearer bg stays at the floor and the other moves further out.

The xterm-256 approximation of the ANSI hues (what tmux sends a terminal
without truecolor) keeps a 4.5:1 floor. Every terminal configured here sets
the 16 slots to exact hex, and the cube cannot reach 7:1 in every hue: its
darkest green, (0,95,0), is 6.96:1 on grey 238, so demanding AAA there drove
light-mode greens to grey.

Usage:
  aaa.py [CATALOG ...]           report how many colours would change (exit 1 if any)
  aaa.py --write [CATALOG ...]   rewrite failing colours in place
"""

from __future__ import annotations

import argparse
import copy
import re
import sys
from pathlib import Path
from typing import Any

import apple
import tomllib
from sdk_colour import maths

RAMP_STEP = apple.RAMP_STEP
ANSI_HUES = tuple(f"c{i}" for i in (*range(1, 7), *range(9, 15)))
STRUCTURAL = {"dark": ("c8", "c7", "c15"), "light": ("c0", "c8", "c7")}
SURFACE_TEXT = (
    "accent_on_surface",
    "secondary_on_surface",
    "tertiary_on_surface",
    "text_muted",
)


def _keep_ramp(term: dict[str, str], dark: bool) -> None:
    """Restore c0 < c8 < c7 <= c15 after the floors moved c7 and c8.

    Dark: c8 sits nearest bg, so c7 and then c15 move up. Light: c7 sits
    nearest bg, so c8 and then c0 move down. Moving away from bg only ever
    raises contrast, so the AAA floors still hold afterwards.
    """
    if dark:
        term["c7"] = maths.beyond(term["c7"], term["c8"], True, RAMP_STEP)
        term["c15"] = maths.beyond(term["c15"], term["c7"], True, 1.0)
    else:
        term["c8"] = maths.beyond(term["c8"], term["c7"], False, RAMP_STEP)
        term["c0"] = maths.beyond(term["c0"], term["c8"], False, 1.0)


def _tint(value: str, lightness: float, chroma_cap: float) -> str:
    """`value`'s hue at a fixed lightness, chroma capped (then gamut-clipped)."""
    _l, a, b = maths.lab(maths.hex_rgb(value))
    chroma = (a * a + b * b) ** 0.5
    scale = min(1.0, chroma_cap / chroma) if chroma else 0.0
    return maths.rgb_hex(maths.rgb_of(lightness, a * scale, b * scale))


def _secondary_container(ui: dict[str, str], dark: bool) -> None:
    """Fill the tinted block behind the tmux clock and its text colour."""
    if "secondary" not in ui:
        return
    ui["secondary_container"] = _tint(
        ui["secondary"], 24.0 if dark else 93.0, 26.0 if dark else 12.0
    )
    ui["on_secondary_container"] = _tint(ui["secondary"], 82.0 if dark else 28.0, 40.0)
    ui["on_secondary_container"] = maths.legible(
        ui["on_secondary_container"], [ui["secondary_container"]]
    )


GREY_SLOTS = 12


def text_greys(bg: str, dark: bool) -> list[str]:
    """Twelve AAA greys for the text half of the xterm-256 grey ramp."""
    if dark:
        near, far = maths.legible("#808080", [bg]), "#eeeeee"
    else:
        near, far = maths.legible("#767676", [bg]), "#080808"
    start, end = maths.lab(maths.hex_rgb(near))[0], maths.lab(maths.hex_rgb(far))[0]
    steps = [start + (end - start) * i / (GREY_SLOTS - 1) for i in range(GREY_SLOTS)]
    greys = [maths.legible(maths.rgb_hex(maths.rgb_of(lightness, 0.0, 0.0)), [bg]) for lightness in steps]
    return greys if dark else greys[::-1]


def enforce(theme: dict[str, Any]) -> dict[str, Any]:
    """Return a copy of `theme` whose text colours all reach AAA."""
    out = copy.deepcopy(theme)
    term, ui = out["term"], out["ui"]
    bg = term["bg"]
    for key in ANSI_HUES:
        term[key] = maths.legible(term[key], [bg], xterm_bg=bg)
    for key in STRUCTURAL[out["mode"]]:
        term[key] = maths.legible(term[key], [bg])
    _keep_ramp(term, out["mode"] == "dark")
    term["sel_fg"] = maths.legible(term["sel_fg"], [term["sel_bg"]])
    if "cursor_text" in term:
        term["cursor_text"] = maths.legible(term["cursor_text"], [term["cursor"]])
    surfaces = [bg, ui["panel"], ui["border"]]
    for key in SURFACE_TEXT:
        ui[key] = maths.legible(ui[key], surfaces)
    _secondary_container(ui, out["mode"] == "dark")
    for index, grey in enumerate(text_greys(bg, out["mode"] == "dark")):
        term[f"grey{index}"] = grey
    return out


_SECTION = re.compile(r"^\[themes\.([^.\]]+)\.(term|ui)\]\s*$")
_ENTRY = re.compile(r'^(\s*)([a-z0-9_]+)(\s*=\s*)"(#[0-9a-fA-F]{6})"(.*)$')


def _changes(catalog: dict[str, Any]) -> dict[tuple[str, str, str], str]:
    changed = {}
    for name, theme in catalog.get("themes", {}).items():
        if not isinstance(theme, dict) or "term" not in theme or "ui" not in theme:
            continue
        fixed = enforce(apple.apply(theme))
        for table in ("term", "ui"):
            for key, value in fixed[table].items():
                if value != theme[table].get(key):
                    changed[(name, table, key)] = value
    return changed


def _rewrite(text: str, changed: dict[tuple[str, str, str], str]) -> str:
    """Swap changed values in place so comments and alignment survive.

    Keys a table does not have yet (derived roles) go after its last entry.
    """
    lines, section, last = [], None, {}
    pending = dict(changed)
    for line in text.splitlines(keepends=True):
        header = _SECTION.match(line)
        if header:
            section = header.groups()
        elif line.startswith("["):
            section = None
        entry = _ENTRY.match(line)
        if section and entry:
            last[section] = len(lines)
            value = pending.pop((*section, entry.group(2)), None)
            if value is not None:
                indent, key, sep, _old, rest = entry.groups()
                line = f'{indent}{key}{sep}"{value}"{rest}\n'
        lines.append(line)
    # Bottom-up, so an insertion never shifts a position still to be used.
    inserts = sorted(
        (
            (last[(name, table)] + 1, key, value)
            for (name, table, key), value in pending.items()
        ),
        reverse=True,
    )
    for at, key, value in inserts:
        lines.insert(at, f'{key} = "{value}"\n')
    return "".join(lines)


def main(argv: list[str] | None = None) -> int:
    repo = Path(__file__).resolve().parents[3]
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("catalogs", nargs="*", type=Path)
    parser.add_argument("--write", action="store_true", help="rewrite in place")
    args = parser.parse_args(argv)
    paths = args.catalogs or [
        repo / "defaults/.theme-manifest/themes.toml",
        repo / "plugins/theme/libexec/fallback-themes.toml",
    ]
    pending = 0
    for path in paths:
        text = path.read_text(encoding="utf-8")
        changed = _changes(tomllib.loads(text))
        pending += len(changed)
        if args.write and changed:
            path.write_text(_rewrite(text, changed), encoding="utf-8")
        verb = "rewrote" if args.write else "would change"
        print(f"{path.name}: {verb} {len(changed)} colour(s)")
    return 0 if args.write or not pending else 1


if __name__ == "__main__":
    sys.exit(main())
