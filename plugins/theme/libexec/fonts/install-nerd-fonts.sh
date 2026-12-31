#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: dot theme font install [NAME...]
# Install Nerd Fonts by the names of their release files (JetBrainsMono).
# proofs/Dotfiles/Fonts.lean: a font that fails leaves what was there and
# stops no other, and the command succeeds when every one is installed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/ui.sh"
# shellcheck source=../../../../lib/dot/verified-download.sh disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/verified-download.sh"

ui_init
ui_header "Nerd Fonts"

DEFAULT_FONTS="JetBrainsMono FiraCode Iosevka"
read -r -a FONTS <<<"${*:-$DEFAULT_FONTS}"
FONT_VERSION="v3.4.0"
FONT_BASE_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/${FONT_VERSION}"
FONT_CHECKSUM_URL="${FONT_BASE_URL}/SHA-256.txt"

# font_unpack ZIP DIR: the fonts of ZIP in DIR, each file whole: unpacked beside
# DIR first, where no program looks for fonts, then moved.
font_unpack() (
  to="${2:?}"
  part="$(mktemp -d "$(dirname "$to")/.fonts.part.XXXXXX")" || exit 1
  trap 'rm -rf "${part:?}"' EXIT
  unzip -o "$1" -d "$part" >/dev/null && [[ -n "$(ls "$part")" ]] || exit 1
  mkdir -p "$to" && mv -f "${part:?}"/* "${to:?}"
)

install_linux() (
  target_dir="$HOME/.local/share/fonts/$1NerdFont"
  asset="$1.zip"
  mkdir -p "$(dirname "$target_dir")" && tmp_dir="$(umask 077 && mktemp -d)" || exit 1
  trap 'rm -rf "${tmp_dir:?}"' EXIT
  ui_info "Downloading" "$1 Nerd Font"
  download_verified_asset "$FONT_BASE_URL/$asset" "$FONT_CHECKSUM_URL" "$asset" "$tmp_dir/$asset" 104857600 || exit 1
  if ! font_unpack "$tmp_dir/$asset" "$target_dir"; then
    ui_err "Unzip failed" "$asset"
    exit 1
  fi
  if command -v fc-cache >/dev/null; then
    fc-cache -f "$target_dir" || ui_warn "Font cache" "fc-cache failed: programs may find $1 later"
  fi
  ui_ok "Installed" "$target_dir"
)

install_macos() {
  local cask
  cask="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$cask" in
    jetbrainsmono) cask="jetbrains-mono" ;;
    firacode) cask="fira-code" ;;
  esac
  brew install --cask "font-$cask-nerd-font"
}

# fonts_valid NAME...: the name becomes a folder's and a word of a command, so
# "../x" and "--force" are none.
fonts_valid() {
  local font LC_ALL=C
  for font in "$@"; do
    [[ "$font" =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] && continue
    ui_err "Not a font name" "$font. Nothing was installed. The names are those of the files at https://github.com/ryanoasis/nerd-fonts/releases, without .zip"
    return 1
  done
}

# fonts_install INSTALLER NAME...: try each, then say which failed.
fonts_install() {
  local installer="$1" font failed=""
  shift
  for font in "$@"; do
    "$installer" "$font" || failed="$failed $font"
  done
  [[ -n "$failed" ]] || return 0
  ui_err "Not installed" "${failed# }"
  return 1
}

fonts_valid "${FONTS[@]}" || exit 64
case "$(uname -s)" in
  Linux) fonts_install install_linux "${FONTS[@]}" ;;
  Darwin)
    if ! command -v brew >/dev/null; then
      ui_err "Homebrew" "not found. Install font manually."
      exit 1
    fi
    # An old Homebrew keeps the fonts in this tap; a new one has none.
    brew tap homebrew/cask-fonts >/dev/null 2>&1 || true
    fonts_install install_macos "${FONTS[@]}"
    ;;
  *)
    ui_err "Unsupported OS" "font install"
    exit 1
    ;;
esac
