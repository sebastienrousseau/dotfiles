#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Install Nerd Fonts (JetBrainsMono & Symbols)
# This script runs when the checksum of this file changes (user triggered or manual update)

set -euo pipefail

# chezmoi names <repo>/defaults as its source; the libraries are in <repo>.
strip_defaults_dir() {
  if [[ "$(basename "$SOURCE_ROOT")" == "defaults" ]]; then
    SOURCE_ROOT="$(dirname "$SOURCE_ROOT")"
  fi
}

# Sets SOURCE_ROOT from DOTFILES_SOURCE_DIR, this script's own checkout, or
# chezmoi, in that order.
resolve_source_root() {
  local script_root
  SOURCE_ROOT="${DOTFILES_SOURCE_DIR:-}"
  strip_defaults_dir
  if [[ -z "$SOURCE_ROOT" ]]; then
    script_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
    if [[ -r "$script_root/lib/dot/verified-download.sh" ]]; then
      SOURCE_ROOT="$script_root"
    fi
  fi
  if [[ -z "$SOURCE_ROOT" ]] && command -v chezmoi >/dev/null 2>&1; then
    SOURCE_ROOT="$(chezmoi source-path 2>/dev/null || true)"
    strip_defaults_dir
  fi
}

resolve_source_root
if [[ -z "$SOURCE_ROOT" || ! -r "$SOURCE_ROOT/lib/dot/verified-download.sh" ]]; then
  printf '[ERROR] verified-download.sh not found; refusing unverified font installation\n' >&2
  exit 1
fi
# shellcheck source=../../lib/dot/verified-download.sh disable=SC1091
source "$SOURCE_ROOT/lib/dot/verified-download.sh"
# archive_paths_are_safe: no links, no paths leaving the font directory.
# shellcheck source=../lib/logging.sh disable=SC1091
source "$SOURCE_ROOT/install/lib/logging.sh"
# shellcheck source=../lib/installers.sh disable=SC1091
source "$SOURCE_ROOT/install/lib/installers.sh"

# Support for DOTFILES_SILENT
log_info() { if [[ "${DOTFILES_SILENT:-0}" != "1" ]]; then printf '\n[INFO] %s\n' "$*"; fi; }

FONT_VERSION="v3.5.1"
NERD_FONT_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/${FONT_VERSION}"
NERD_FONT_CHECKSUM_URL="${NERD_FONT_URL}/SHA-256.txt"

# Define fonts to install
FONTS=(
  "JetBrainsMono"
  "NerdFontsSymbolsOnly"
)

# Detect OS and set font directory
if [[ "$(uname)" == "Darwin" ]]; then
  FONT_DIR="$HOME/Library/Fonts"
  OS_TYPE="macOS"
else
  FONT_DIR="$HOME/.local/share/fonts"
  OS_TYPE="Linux"
fi

mkdir -p "$FONT_DIR"

# Idempotency check: only install if fonts are missing or version mismatch
# We use a simple marker file to track version
MARKER_FILE="$FONT_DIR/.nerd-fonts-version"
if [[ -f "$MARKER_FILE" ]] && [[ "$(cat "$MARKER_FILE")" == "$FONT_VERSION" ]]; then
  log_info "Nerd Fonts ($FONT_VERSION) already installed. Skipping."
  exit 0
fi

TMP_DIR="$(umask 077 && mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

log_info "Installing Nerd Fonts ($FONT_VERSION) for $OS_TYPE..."

# install_font <font>: download and verify one font archive, then check every
# entry (no links, no paths leaving the directory) before it is extracted into
# the font directory. Run in a subshell: a refusal exits it. The .tar.xz, not
# the .zip: JetBrainsMono.zip is 134 MB, over the 100 MiB download cap, and
# its .tar.xz is 7 MB (tar reads xz on GNU and BSD systems; no unzip needed).
install_font() {
  local font="$1"
  [[ "${DOTFILES_SILENT:-0}" == "1" ]] || echo "   -> Processing $font..."
  download_verified_asset \
    "${NERD_FONT_URL}/${font}.tar.xz" \
    "$NERD_FONT_CHECKSUM_URL" \
    "${font}.tar.xz" \
    "$TMP_DIR/${font}.tar.xz" \
    104857600
  archive_paths_are_safe tar "$TMP_DIR/${font}.tar.xz"
  tar -xf "$TMP_DIR/${font}.tar.xz" -C "$FONT_DIR"
  rm -f "$TMP_DIR/${font}.tar.xz"
}

# wait_all <pid>...: 0 only when every background install succeeded.
wait_all() {
  local pid failed=0
  for pid in "$@"; do
    wait "$pid" || failed=1
  done
  return "$failed"
}

# Parallel download and extraction; a refused or failed font fails the run
# before the version marker is written.
pids=()
for font in "${FONTS[@]}"; do
  (install_font "$font") &
  pids+=("$!")
done
if ! wait_all "${pids[@]}"; then
  printf '[ERROR] Nerd Fonts install failed; nothing recorded\n' >&2
  exit 1
fi

# Save version marker
echo "$FONT_VERSION" >"$MARKER_FILE"

# Cleanup Windows compatible files if they exist (optional, mostly for cleanliness)
rm -f "$FONT_DIR/"*Windows Compatible.ttf* 2>/dev/null || true

update_font_cache() {
  command -v fc-cache >/dev/null || return 0
  if [[ "${DOTFILES_SILENT:-0}" != "1" ]]; then
    echo "   -> Updating font cache..."
  fi
  fc-cache -f "$FONT_DIR" >/dev/null 2>&1
}

update_font_cache

log_info "Nerd Fonts installed successfully!"
