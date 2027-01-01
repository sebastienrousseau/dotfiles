#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# test-kind: structural
# Every text in every program is at 7:1 (WCAG 2.2 AAA), in light and in dark:
# the roles that the settings draw text with are, in each theme, and no
# settings file brings a colour of its own or takes a block's colour for text.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "every_theme_keeps_the_roles_of_text_readable"
low="$(python3 -I - "$REPO_ROOT/defaults/.theme-manifest/themes.toml" <<'PY'
import sys
import tomllib


def light(colour):
    parts = [int(colour[i : i + 2], 16) / 255 for i in (1, 3, 5)]
    parts = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in parts]
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]


def contrast(a, b):
    a, b = sorted((light(a), light(b)), reverse=True)
    return (a + 0.05) / (b + 0.05)


themes = tomllib.load(open(sys.argv[1], "rb"))["themes"]
for name, theme in themes.items():
    term, ui = theme["term"], theme["ui"]
    # What programs draw on the ground of the terminal, and as a block under it.
    hues = [f"c{n}" for n in (*range(1, 7), 8, *range(9, 15))]
    pairs = [(role, term[role], term["bg"]) for role in ("fg", *hues)]
    pairs.append(("selection", term["sel_fg"], term["sel_bg"]))
    # What stands on the panel: bars, tips, menus, a raised card.
    on_panel = ("text_muted", "accent_on_surface", "secondary_on_surface", "tertiary_on_surface")
    pairs += [(role, ui[role], ui["panel"]) for role in on_panel]
    pairs += [("fg on panel", term["fg"], ui["panel"]), ("accent block", ui["accent_text"], ui["accent"])]
    blocks = ("error", "warning", "success", "info")
    pairs += [(f"{role} block", ui["status_text"], ui[role]) for role in blocks]
    for role, ink, ground in pairs:
        found = contrast(ink, ground)
        if found < 7:
            print(f"{name}: {role} is at {found:.2f}")
print(f"{len(themes) > 1}")
PY
)"
assert_equals "True" "$low" "all of them, at 7:1 or more"

# settings <pattern>: the lines of the settings that match, without comments.
settings() {
  (cd "$REPO_ROOT/defaults" && grep -rnE "$1" dot_config dot_Xresources.tmpl dot_bashrc modify_dot_gitconfig dot_warp |
    grep -vE ':[0-9]+: *(#|//|--|!)')
}

# A shadow, the scrollbar's handle, the frame of a session, and the desktop
# shell's own settings, which it draws with colours it makes from the wallpaper.
test_start "no_program_brings_colours_of_its_own"
own="$(settings '#[0-9a-fA-F]{6}\b|color=[0-9a-f]{6}\b' |
  grep -vE '^dot_config/(dms/settings\.json|nvim/lua/plugins/ui\.lua|tmux/tmux\.conf\.tmpl:[0-9]+:.*"frame")' | cut -c1-140)"
assert_equals "" "$own" "they are the theme's or the terminal's"

test_start "a_block_colour_is_never_text"
blocks="$(settings '(\bfg|[^-]\bcolor|foreground)["]?\]? *[:=] *["'"'"']?\{\{ *\$(t\.ui|ui)\.(error|warning|success|info|accent|secondary|tertiary) *\}\}' | cut -c1-160)"
assert_equals "" "$blocks" "ui.error and its like fall to 2:1 on a light ground"

test_start "no_text_is_made_faint"
faint="$(cd "$REPO_ROOT" && grep -rnE '\\(033|e|x1b)\[2m|\bbold dimmed\b|"dimmed' bin lib scripts plugins install.sh defaults/dot_config defaults/dot_local/bin defaults/.chezmoitemplates | cut -c1-140)"
assert_equals "" "$faint" "a terminal draws faint text at about half its contrast"

test_start "no_window_lets_the_wallpaper_through"
clear="$(settings '(opacity|inactive_pane_hsb|dim_opacity)[^#]*[ =]0\.[0-9]|^[^:]*waybar[^:]*:[0-9]+: +(color|background): alpha' | grep -v '^dot_config/dms/' | cut -c1-140)"
assert_equals "" "$clear" "text on something see-through has no contrast that anyone can promise"

test_start "fzf_has_the_same_colours_in_every_shell"
words="$(sed -n 's/^16,fg/16,fg/p' "$REPO_ROOT/defaults/.chezmoitemplates/fzf-terminal-colors")"
assert_contains "16,fg:-1,bg:-1," "$words" "those of the terminal"
for file in dot_bashrc dot_config/fzf/fzf.zsh; do
  assert_equals 1 "$(grep -cF -- "--color=$words" "$REPO_ROOT/defaults/$file")" "$file"
done

COPY="$(mktemp -d)"
trap 'rm -rf "${COPY:?}"' EXIT

test_start "the_manual_can_be_read_in_light_and_dark"
low="$(python3 -B - "$REPO_ROOT" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])
sys.path.insert(0, str(root / "lib/dot"))
from colour import maths

css = (root / "tools/docs/manual/style.css").read_text()
own = (root / "tools/docs/manual/colours.css").read_text()
at = css.index("prefers-color-scheme: dark")
colours = {}
half = own.index("prefers-color-scheme: dark")
for mode, part in (("light", css[:at] + own[:half]), ("dark", css[at:] + own[half:])):
    colours |= dict(re.findall(r"(--[\w-]+):\s*(#[0-9a-fA-F]{6})\b", part))
    grounds = [k for k in colours if re.search("bg", k)]
    inks = [k for k in colours if not re.search("bg|border|divider|brand-text", k)]
    pairs = [(i, g) for i in inks for g in grounds] + [("--brand-text", "--brand"), ("--brand-text", "--brand-hover")]
    for ink, ground in pairs:
        got = maths.contrast(maths.hex_rgb(colours[ink]), maths.hex_rgb(colours[ground]))
        if got < 7:
            print(f"{mode}: {ink} on {ground} is at {got:.2f}")
print(len(pairs) > 40)
PY
)"
assert_equals "True" "$low" "each text on each ground, and the words on a button"

test_start "a_beonux_is_told_to_dot_ui"
mkdir "${COPY:?}/has"
printf '#!/bin/sh\n' >"${COPY:?}/has/beonux-assist"
chmod +x "${COPY:?}/has/beonux-assist"
told() { PATH="$1:/usr/bin:/bin" HOME="$COPY" XDG_CONFIG_HOME="" bash -c 'source "$1/lib/dot/ui.sh" && _ui_export_theme_colors; echo "${DOT_UI_BEONUX:-}"' _ "$REPO_ROOT"; }
assert_equals "|1" "$(told "$COPY/none")|$(told "$COPY/has")" "where its assistant is installed, and only there"

print_summary
