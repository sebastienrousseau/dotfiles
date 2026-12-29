#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The macOS desktop target of dot-theme-sync, which sources this file: the
# dark or light appearance and the accent and highlight colours. Uses
# CHEZMOI_SRC, RELOADED, SKIPPED and the output helpers from dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# _macos_theme_accent <theme>: macos_accent from themes.toml (set by
# extract-theme.py from the wallpaper's hue), else -1, Graphite.
_macos_theme_accent() {
  local themes_file="$CHEZMOI_SRC/.theme-manifest/themes.toml" accent=""
  if [[ -f "$themes_file" ]]; then
    accent="$(awk -v n="$1" '
        $0 == "[themes." n "]" { found=1; next }
        /^\[/ { found=0 }
        found && /^macos_accent/ { sub(/.*= */, ""); print; exit }
      ' "$themes_file")"
  fi
  printf '%s\n' "${accent:--1}"
}

# _macos_highlight_color <accent>: the highlight that matches an accent, as
# macOS stores it (RGB + name).
_macos_highlight_color() {
  case "$1" in
    -1) echo "0.847059 0.847059 0.862745 Graphite" ;;
    0) echo "0.968627 0.831373 0.792157 Red" ;;
    1) echo "0.968627 0.890196 0.745098 Orange" ;;
    2) echo "1.000000 0.937255 0.690196 Yellow" ;;
    3) echo "0.752941 0.964706 0.678431 Green" ;;
    4) echo "0.698039 0.843137 1.000000 Blue" ;;
    5) echo "0.968627 0.831373 1.000000 Purple" ;;
    6) echo "1.000000 0.749020 0.823529 Pink" ;;
    *) echo "0.698039 0.843137 1.000000 Blue" ;;
  esac
}

# _macos_refresh_apps: make running apps pick up the new accent and
# highlight preferences.
_macos_refresh_apps() {
  killall -HUP cfprefsd 2>/dev/null || true
  killall SystemUIServer 2>/dev/null || true
  killall Dock 2>/dev/null || true
  killall "System Settings" 2>/dev/null || true
}

# _reload_macos_desktop <theme> <mode>: the system appearance, then the
# accent and highlight, for consistency with the theme's family.
_reload_macos_desktop() {
  local theme="$1" color_scheme="dark" dark_bool="true" changed=0 accent highlight
  if ! command -v osascript &>/dev/null; then
    SKIPPED+=("desktop")
    _skip "Desktop" "osascript not available"
    return
  fi
  if [[ "$2" == "light" ]]; then
    dark_bool="false"
    color_scheme="light"
  fi
  accent="$(_macos_theme_accent "$theme")"
  highlight="$(_macos_highlight_color "$accent")"

  if osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $dark_bool" >/dev/null 2>&1; then
    changed=1
  fi
  if defaults write -g AppleAccentColor -int "$accent" >/dev/null 2>&1 &&
    defaults write -g AppleHighlightColor -string "$highlight" >/dev/null 2>&1; then
    changed=1
  fi

  if [[ $changed -eq 0 ]]; then
    SKIPPED+=("desktop")
    _skip "Desktop" "macOS appearance unchanged"
    return
  fi
  _macos_refresh_apps
  RELOADED+=("desktop")
  _ok "Desktop" "macOS ${color_scheme}, accent ${accent}"
}
