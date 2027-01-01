#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# extract-theme.py from a picture to a theme, with a stand-in for ImageMagick
# that prints the pixels of a case: a picture it cannot read, one without
# colour, one of a few colours, and a background a person chose.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/extract.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home/Pictures"
cat >"$WORK/bin/magick" <<'STAND_IN'
#!/bin/sh
echo "$*" >"$WORK/asked"
cat "$WORK/pixels"
exit "$(cat "$WORK/status")"
STAND_IN
chmod +x "${WORK:?}/bin/magick"
: >"$WORK/home/Pictures/My  Lake_view!.heic"
PICTURE="$WORK/home/Pictures/My  Lake_view!.heic"

# pixels RED,GREEN,BLUE:COUNT...: the picture, as ImageMagick writes it.
pixels() {
  local part i
  echo 0 >"$WORK/status"
  {
    echo "# ImageMagick pixel enumeration: 9,9,255,srgb"
    echo "a line without a colour"
    echo "0,0: (none)"
    echo "0,0: (1.5,2,3)"
    for part in "$@"; do
      for ((i = 0; i < ${part#*:}; i++)); do echo "$i,0: (${part%:*})  #000000  srgb(${part%:*})"; done
    done
  } >"$WORK/pixels"
}
# extract [NAME=VALUE...] -- ARGS...: sets OUT, ERR and RC.
extract() {
  local -a vars=()
  while [[ "$1" != -- ]]; do vars+=("$1") && shift; done
  shift
  RC=0
  OUT="$(env HOME="$WORK/home" WORK="$WORK" PATH="$WORK/bin:$PATH" PYTHONDONTWRITEBYTECODE=1 ${vars[@]+"${vars[@]}"} \
    python3 "$REPO_ROOT/plugins/theme/libexec/extract-theme.py" "$@" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
}
# value PATH...: one value of the theme in OUT.
value() { python3 -c 'import json,sys; t = json.loads(sys.argv[1]); print(*(t[a][b] if b else t[a] for a, _, b in (p.partition(".") for p in sys.argv[2:])))' "$OUT" "$@"; }
# contrast A B: how well A reads on B, to one place.
contrast() { python3 -c '
import sys
def light(colour):
    parts = [int(colour[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    parts = [p / 12.92 if p <= 0.04045 else ((p + 0.055) / 1.055) ** 2.4 for p in parts]
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2] + 0.05
print(int(max(map(light, sys.argv[1:])) / min(map(light, sys.argv[1:])) >= 4.5))' "$@"; }

test_start "a_picture_that_cannot_be_read_ends_in_one_line"
extract -- "$WORK/none.jpg"
assert_equals "1||Error: Image not found: $WORK/none.jpg" "$RC|$OUT|$ERR" "one that is not there"
pixels
echo 1 >"$WORK/status"
extract -- "$PICTURE"
assert_equals "1||1" "$RC|$OUT|$(grep -c '^Error: ImageMagick failed' "$WORK/err")" "one that ImageMagick refuses"
assert_not_contains "Traceback" "$ERR" "and no more than that"
pixels
extract -- "$PICTURE"
assert_equals "1||Error: no pixels extracted" "$RC|$OUT|$ERR" "one without a pixel"

test_start "a_picture_gives_a_theme_its_name_and_mode"
pixels 20,40,90:60 200,80,40:20
extract -- "${PICTURE}[3]" --format json
assert_equals "0" "$RC" "it succeeds: $ERR"
assert_equals "my-lake-view-dark dark ~/Pictures/My  Lake_view!.heic custom" "$(value name mode wallpaper source)" "a dark picture; the home is not in the path"
assert_contains "${PICTURE}[3] -resize 80x80>" "$(cat "$WORK/asked")" "of the frame that was asked for"
pixels 235,240,250:60 200,80,40:20
extract -- "$PICTURE" --source system
assert_equals "0" "$RC" "and as TOML"
assert_contains '[themes.my-lake-view-light]' "$OUT" "a light one"
assert_contains 'source = "system"' "$OUT" "with its source"
extract -- "$PICTURE" --name sea-dark --format json
assert_equals "sea-dark dark" "$(value name mode)" "a name says the mode"
extract -- "$PICTURE" --name sea-light --format json
assert_equals "sea-light light" "$(value name mode)" "either way"
extract -- "$PICTURE" --name 'a"b'
assert_equals "1|" "$RC|$OUT" "and a name that is none is refused"
assert_contains 'Error: invalid theme name' "$ERR" "in words"

test_start "a_black_picture_has_a_theme_too"
pixels 0,0,0:2100 255,255,255:3
extract -- "$PICTURE" --clusters 3 --format json
assert_equals "0|dark" "$RC|$(value mode)" "though hardly a pixel has a colour"
first="$OUT"
extract -- "$PICTURE" --clusters 3 --format json
assert_equals "$first" "$OUT" "and the same each time, with hardly a colour"
colours=()
for i in {0..249}; do colours+=("$((i)),$((i * 7 % 250)),$((i * 31 % 250)):10"); done
pixels "${colours[@]}"
extract -- "$PICTURE" --format json
first="$OUT"
extract -- "$PICTURE" --format json
assert_equals "$first" "$OUT" "or with more pixels than are looked at"

test_start "the_accent_picks_the_themes_of_other_programs"
for row in "255,60,150 6 catppuccin mocha" "250,60,50 0 catppuccin mocha" "240,130,20 1 everforest hard" "230,200,20 2 everforest hard" "190,200,20 2 everforest hard" \
  "40,170,60 3 everforest hard" "0,150,190 4 tokyonight night" "40,90,220 4 catppuccin mocha" "150,60,200 5 catppuccin mocha"; do
  read -r colour accent editor <<<"$row"
  pixels "$colour:50"
  extract -- "$PICTURE" --name x-dark --format json
  assert_equals "$accent $editor" "$(value macos_accent app.nvim app.nvim_style)" "for $colour"
done

test_start "a_background_of_your_own_keeps_its_text_readable"
pixels 32,96,192:50
for row in "BG_DARK #ffffff dark" "BG_DARK #808080 dark" "BG_LIGHT #000000 light" "BG_LIGHT #777777 light" \
  "BG_DARK #942355 dark" "BG_LIGHT #fb6415 light"; do
  read -r name colour mode <<<"$row"
  extract "DOTFILES_TERM_$name=$colour" DOTFILES_TERM_TINT=0 -- "$PICTURE" --name "x-$mode" --format json
  quiet="$(value ui.text_muted)"
  assert_equals "$colour 1 1" "$(value term.bg) $(contrast "$quiet" "$(value ui.panel)") $(contrast "$quiet" "$(value ui.border)")" \
    "$colour, and the quiet text on both surfaces"
done
extract -- "$PICTURE" --name x-dark --format json
first="$OUT"
extract DOTFILES_TERM_BG_DARK='#zzzzzz' -- "$PICTURE" --name x-dark --format json
assert_equals "$first" "$OUT" "what is no colour changes nothing"

print_summary
