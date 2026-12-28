#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# Which wallpaper scripts/theme/apply-gnome-theme.sh sets for a theme: one of
# the collection's pair, a lone image, the Catppuccin flavour's own, or none.
# Runs the script with a gsettings stub that records what it is told, in a
# temporary HOME.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

if [[ -d /usr/share/backgrounds/catppuccin ]]; then
  echo "SKIP: this host has its own Catppuccin wallpapers"
  echo "RESULTS:0:0:0"
  exit 0
fi

APPLY="$REPO_ROOT/scripts/theme/apply-gnome-theme.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gnome-wp.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
mkdir -p "$STUBS" "$WORK/home/.themes/Catppuccin-Mocha"
printf '#!/bin/sh\necho "$*" >>"%s/log"\n' "$WORK" >"$STUBS/gsettings"
chmod +x "${STUBS:?}/gsettings"
NO_SHUF="$(host_path_without "$WORK/sys" shuf gsettings gnome-extensions)"

# apply <theme> <wallpaper-dir>: sets OUT, and URIS to the light, dark and
# lock screen wallpapers without their folder.
apply() {
  local key
  : >"$WORK/log"
  OUT="$(env -i HOME="$WORK/home" PATH="$STUBS:$NO_SHUF" XDG_CURRENT_DESKTOP=GNOME \
    DOTFILES_WALLPAPER_DIR="$2" bash "$APPLY" "$1" 2>&1 </dev/null)"
  URIS=""
  for key in "background picture-uri" "background picture-uri-dark" "screensaver picture-uri"; do
    URIS="$URIS $(sed -n "s|^set org.gnome.desktop.$key file://.*/||p" "$WORK/log")"
  done
}

mkdir -p "$WORK/pair" "$WORK/lone" "$WORK/empty"
: >"$WORK/pair/a-light.jpg"
: >"$WORK/pair/a-dark.jpg"
: >"$WORK/lone/b-dark.jpg"

test_start "wallpaper_pair_follows_the_mode"
apply tokyo-night "$WORK/pair"
assert_equals " a-light.jpg a-dark.jpg a-dark.jpg" "$URIS" "a dark theme locks with the dark image"
apply adwaita "$WORK/pair"
assert_equals " a-light.jpg a-dark.jpg a-light.jpg" "$URIS" "any other theme counts as light"
assert_contains "Wallpaper set (light): a-light.jpg" "$OUT" "the choice is reported"
assert_contains "set org.gnome.desktop.background picture-options zoom" "$(cat "$WORK/log")" "the image is zoomed"

test_start "wallpaper_without_its_pair_is_used_everywhere"
apply catppuccin-mocha "$WORK/lone"
assert_equals " b-dark.jpg b-dark.jpg b-dark.jpg" "$URIS" "one image for all three"

test_start "wallpaper_none_warns"
apply catppuccin-mocha "$WORK/empty"
assert_equals "   " "$URIS" "nothing is set"
assert_contains "No dark wallpapers found in $WORK/empty" "$OUT" "and the reason is given"
assert_contains "applied successfully" "$OUT" "the theme is still applied"

test_start "wallpaper_falls_back_to_the_catppuccin_flavour"
mkdir -p "$WORK/home/.local/share/backgrounds/catppuccin"
: >"$WORK/home/.local/share/backgrounds/catppuccin/cat_mocha.png"
apply catppuccin-mocha "$WORK/missing"
assert_equals " cat_mocha.png cat_mocha.png cat_mocha.png" "$URIS" "the flavour's image is used"
apply tokyo-night "$WORK/missing"
assert_equals "   " "$URIS" "but not for another theme"

print_summary
