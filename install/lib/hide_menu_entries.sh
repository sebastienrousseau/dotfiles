#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Hide duplicate/unwanted menu entries
# Strategy: Prefer Native (.deb) over Flatpak (com.*) to avoid duplicates.
set -euo pipefail

# Cross-platform sed in-place (BSD vs GNU)
sed_in_place() {
  if sed --version >/dev/null 2>&1; then
    sed -i "$@" # GNU
  else
    sed -i '' "$@" # BSD (macOS)
  fi
}

# This script only applies to Linux desktop environments
[[ "$(uname -s)" != "Linux" ]] && exit 0

# Apps to HIDE (Flatpaks/Snaps/Other duplicates)
HIDDEN_APPS=(
  "vim.desktop"               # Prefer Neovim
  "com.google.Chrome.desktop" # Hide Flatpak Chrome, keep Native
  "com.brave.Browser.desktop" # Hide Flatpak Brave, keep Native
  "org.gnome.Tour.desktop"    # Zorin Tour
  "yelp.desktop"              # Help
  "webapp-manager.desktop"    # Web App Manager (often redundant)
  "avahi-discover.desktop"
  "bssh.desktop"
  "bvnc.desktop"
)

# Apps to RESTORE (Unhide Native versions if previously hidden)
RESTORE_APPS=(
  "google-chrome.desktop"
  "brave-browser.desktop"
)

mkdir -p "$HOME/.local/share/applications"
SYS_APPS_DIR="${DOTFILES_SYS_APPS_DIR:-/usr/share/applications}"
FLATPAK_APPS_DIR="${DOTFILES_FLATPAK_APPS_DIR:-/var/lib/flatpak/exports/share/applications}"

_hide_app() {
  local app="$1" src=""
  if [[ -f "$SYS_APPS_DIR/$app" ]]; then
    src="$SYS_APPS_DIR/$app"
  elif [[ -f "$FLATPAK_APPS_DIR/$app" ]]; then
    src="$FLATPAK_APPS_DIR/$app"
  else
    return 0
  fi
  echo "Hiding $app..."
  cp "$src" "$HOME/.local/share/applications/"
  if grep -q "NoDisplay=" "$HOME/.local/share/applications/$app"; then
    sed_in_place 's/^NoDisplay=false/NoDisplay=true/g' "$HOME/.local/share/applications/$app"
  else
    awk '{print} /^\[Desktop Entry\]$/ {print "NoDisplay=true"}' "$src" >"$HOME/.local/share/applications/$app"
  fi
}

echo "--- Hiding Duplicates ---"
for app in "${HIDDEN_APPS[@]}"; do
  _hide_app "$app"
done

echo "--- Restoring Native Apps ---"
for app in "${RESTORE_APPS[@]}"; do
  if [ -f "$HOME/.local/share/applications/$app" ]; then
    echo "Restoring $app (Removing hidden override)..."
    rm "$HOME/.local/share/applications/$app"
  fi
done

update-desktop-database "$HOME/.local/share/applications"
echo "Menu cleanup complete."
