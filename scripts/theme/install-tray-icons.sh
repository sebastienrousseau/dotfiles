#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Install Tray Icons — build the white tray icons of the Adwaita-Tray theme.
##
## The icons are derived from the ones the applications installed, so no
## third-party artwork is kept in this repository. An application that is
## not installed is skipped: the theme inherits Adwaita and hicolor, so it
## stays valid without any of them.
##
## # Environment
## - TRAY_ICON_SOURCE: where applications install their scalable icons
## - XDG_DATA_HOME: where the theme lives (default ~/.local/share)
set -euo pipefail

SOURCE_DIR="${TRAY_ICON_SOURCE:-/usr/share/icons/hicolor/scalable/apps}"
TARGET_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/icons/Adwaita-Tray/scalable/apps"

# The bar recolours icons by brightness, so every visible part is pure white:
# a grey, red or faded part would come out too dim to see in one of the modes.

# Solid when connected (blue upstream), an outline for the other states.
# The wider viewBox brings the glyph to the width of the bar's own icons.
install_nordvpn() {
  local state src fill
  for state in blue white black gray; do
    src="$SOURCE_DIR/nordvpn-tray-$state.svg"
    [[ -f "$src" ]] || continue
    fill='fill="#ffffff"'
    [[ "$state" == blue ]] || fill='fill="none" stroke="#ffffff" stroke-width="28" stroke-linejoin="round"'
    sed -E -e "s/fill=\"#[0-9a-fA-F]{6}\"/$fill/" \
      -e 's/viewBox="0 0 334 334"/viewBox="-29 -29 392 392"/' \
      "$src" >"$TARGET_DIR/${src##*/}"
  done
}

# CachyOS ships a light variant of each icon: use it in place of the blue one,
# with its red badge made white.
install_cachy_update() {
  local name src
  for name in cachy-update cachy-update_updates-available; do
    src="$SOURCE_DIR/$name-light.svg"
    [[ -f "$src" ]] || continue
    sed -E 's/fill="#[0-9a-fA-F]{3,6}"/fill="#ffffff"/g' "$src" >"$TARGET_DIR/$name-blue.svg"
  done
}

mkdir -p "$TARGET_DIR"
install_nordvpn
install_cachy_update
