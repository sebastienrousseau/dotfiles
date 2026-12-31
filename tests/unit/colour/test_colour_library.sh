#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The colour library (lib/dot/colour): Apple's values, how they reach 7:1, and
# the one command that checks colours.toml and writes what the programs take.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

COPY="$(mktemp -d)"
trap 'rm -rf "${COPY:?}"' EXIT

py() {
  PYTHONPATH="$REPO_ROOT/lib/dot" python3 -B -c "from colour import maths, programs, system
$1"
}

test_start "colour_values_match_the_hig_table"
# Spot values from the HIG system colour table (June 9 2025): Default light,
# Default dark, Increased contrast light, Increased contrast dark.
got="$(py 'print(system.SYSTEM["red"], system.SYSTEM["blue"], system.SYSTEM["brown"])')"
assert_equals "('#ff383c', '#ff4245', '#e9152d', '#ff6165') ('#0088ff', '#0091ff', '#1e6ef4', '#5cb8ff') ('#ac7f5e', '#b78a66', '#956d51', '#dba679')" "$got"

test_start "colour_text_prefers_default_then_increased_contrast"
got="$(py '
print(system.text("green", True, ["#1c1c1e"]))   # Default dark reaches 7:1
print(system.text("blue", True, ["#1c1c1e"]))    # Default 5.26, IC 7.90
')"
assert_equals $'#30d158\n#5cb8ff' "$got" "exact Apple values whenever they reach 7:1"

test_start "colour_text_adjusts_only_when_apple_values_cannot_reach_aaa"
got="$(py '
out = system.text("blue", False, ["#ffffff"])
print(out not in system.SYSTEM["blue"], maths.contrast(maths.hex_rgb(out), maths.hex_rgb("#ffffff")) >= 7)
')"
assert_equals "True True" "$got" "light-mode blue is deepened to 7:1"

test_start "colour_block_picks_a_7_to_1_label"
got="$(py '
for dark in (True, False):
    for name in system.SYSTEM:
        b, lab = system.block(name, dark)
        assert maths.contrast(maths.hex_rgb(b), maths.hex_rgb(lab)) >= 7, (name, dark, b, lab)
print(system.block("orange", False))
')"
assert_equals "('#ff8d28', '#000000')" "$got" "every block reads at 7:1; light orange is Apple exact with black"

test_start "colour_bar_blocks_are_white_labelled_and_never_the_bar_colour"
got="$(py '
s = programs.sessions()
assert len({b for b, _ in s}) == len(s) == 10, s
assert all(lab == "#ffffff" for _, lab in s)
assert all(maths.contrast(maths.hex_rgb(b), maths.hex_rgb(l)) >= 7 for b, l in s)
print(sorted(n for n in system.SYSTEM if programs.near_bar(n)))
')"
assert_equals "['cyan', 'teal']" "$got" "10 distinct white-labelled 7:1 blocks; cyan (the bar) and teal (next to it) are reserved"

# A checkout of its own, with the library and nothing of the theme part.
LIBRARY="${COPY:?}/tree/lib/dot/colour"
fresh() {
  rm -rf "${COPY:?}/tree"
  mkdir -p "$LIBRARY"
  cp "$REPO_ROOT"/lib/dot/colour/*.py "$REPO_ROOT/lib/dot/colour/colours.toml" "$LIBRARY/"
}
colours() { python3 -B "$LIBRARY/programs.py" "$@" 2>&1; }
same() {
  local file
  for file in defaults/{.chezmoidata/apple.toml,dot_local/share/dot-{ui,ai-tui}/src/colours/{dot,beonux}.env} \
    docs/site/themes/lucid/_layouts/dot-colours.css tools/docs/manual/colours.css; do
    cmp -s "$COPY/wanted/$file" "$COPY/tree/$file" || echo "$file"
  done
}

test_start "colour_every_program_has_what_the_file_says"
assert_equals "0|colours: all can be read, and every program has them" \
  "$(out="$(python3 -B "$REPO_ROOT/lib/dot/colour/programs.py")" && echo "0|$out" || echo "1|$out")" "as committed"

python3 -B "$REPO_ROOT/lib/dot/colour/programs.py" --write "$COPY/whole" >/dev/null
mv "$COPY/whole" "$COPY/wanted"

test_start "colour_needs_no_theme_part"
fresh
assert_equals "7" "$(colours | grep -c 'is stale: run make colours')" "a check names each file that is missing"
assert_equals "lib" "$(ls "$COPY/tree")" "and writes none"
colours --write >/dev/null
assert_equals "" "$(same)" "the library alone writes all seven"

test_start "colour_one_edit_reaches_every_program"
sed -i.old 's/^SUCCESS = "green"/SUCCESS = "mint"/' "$LIBRARY/colours.toml"
colours --write >/dev/null
assert_equals $'defaults/dot_local/share/dot-ui/src/colours/dot.env\ndefaults/dot_local/share/dot-ai-tui/src/colours/dot.env' "$(same)" "both have the new one, and the rest is as it was"

test_start "colour_what_cannot_be_read_is_never_written"
fresh
colours --write >/dev/null
sed -i.old '/^\[beonux.dark\]/,/^\[beonux.light\]/s/^QUIET .*/QUIET = "#8080A0"/
/^\[beonux.light\]/,$ {
  s/^PROJECT2 .*/PROJECT2 = "#9D120C"/
  /^INFO /d
}' "$LIBRARY/colours.toml"
found="$(colours --write)"
assert_contains "beonux.env: dark QUIET #8080A0 on #1D1E33 is 4." "$found" "a colour that cannot be read is named"
assert_contains "beonux.env: light ERROR and PROJECT2 look alike" "$found" "so are two that mean different things"
assert_contains "beonux.env: light has no INFO" "$found" "and one that is missing"
assert_equals "" "$(same)" "the programs keep what they had"

test_start "colour_no_file_has_one_of_its_own"
literals() { python3 -B "$REPO_ROOT/tools/ci/check-colour-literals.py" "$@" 2>&1; }
assert_equals "0|colour literals: none outside the theme and lib/dot/colour" \
  "$(out="$(literals)" && echo "0|$out" || echo "1|$out")" "tmux, the shells, the editors, dot ai and the scripts"
mkdir -p "$COPY/own/defaults" "$COPY/own/bin"
printf '%s\n' 'set -g status-style "fg=#1a2b3c"' 'set -g pane-border-style "fg=colour240"' \
  'set -g mode-style "fg=colour12"' '# such as #1a2b3c' >"$COPY/own/defaults/tmux.conf"
printf '%s\n' "RED='\\033[38;5;196m'" "BAR='\\033[37;41m'" "TRUE='\\033[38;2;1;2;3m'" "OK='\\033[32m'" >"$COPY/own/bin/tool"
printf 'set titlecolor white,red\nset keycolor cyan\n' >"$COPY/own/defaults/nanorc"
assert_equals $'bin/tool:1:\nbin/tool:2:\nbin/tool:3:\ndefaults/nanorc:1:\ndefaults/tmux.conf:1:\ndefaults/tmux.conf:2:' \
  "$(literals "$COPY/own" | grep -oE '^[a-z/.]+:[0-9]+:')" "one that has is named, and the terminal's own are not"

print_summary
