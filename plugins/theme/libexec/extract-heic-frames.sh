#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# extract-heic-frames.sh — extract per-frame PNGs from dynamic HEIC wallpapers.
#
# Apple's dynamic HEIC format packs two images (frame 0 = light, frame 1 =
# dark) in one container. DMS's matugen worker reads the wallpaper path from
# ~/.local/state/DankMaterialShell/session.json and feeds it to matugen,
# which calls ImageMagick's heif decoder. On many systems (Arch Linux's
# libheif 1.23 + libde265 1.1 is one) that decoder fails to decompress
# Apple's dynamic HEIC with:
#
#   Decoder plugin generated an error: Unspecified: Decoding the input
#   data did not give a decompressed image.
#
# Symptom: every `dot theme <family>` for a HEIC-only family produces
# a matugen "Theme worker FATAL" in the dms journal and the dynamic
# color scheme stops regenerating.
#
# Workaround: pre-extract `{family}-0.png` (light) and `{family}-1.png`
# (dark) PNG frames next to each HEIC. wallpaper-sync.sh's resolver
# prefers `{family}-{0,1}.png` over `{family}.heic`, so DMS gets the
# decodable PNG instead of the broken HEIC.
#
# We use libheif's `heif-dec -d ffmpeg` because libde265 fails where
# the bundled ffmpeg decoder succeeds for the same input.
#
# Usage:
#   bash plugins/theme/libexec/extract-heic-frames.sh                 # all HEICs in default dir
#   bash plugins/theme/libexec/extract-heic-frames.sh --force         # re-extract even if PNGs exist
#   bash plugins/theme/libexec/extract-heic-frames.sh --dry-run       # show what would extract
#   DOTFILES_WALLPAPER_DIR=/path bash scripts/.../extract-heic-frames.sh

set -euo pipefail

WALLPAPER_DIR="${DOTFILES_WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
FORCE=0
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --force | -f) FORCE=1 ;;
    --dry-run | -n) DRY_RUN=1 ;;
    --help | -h)
      sed -n '4,30p' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

# require_inputs: the wallpaper folder and the two decoders.
require_inputs() {
  local cmd
  if [[ ! -d "$WALLPAPER_DIR" ]]; then
    echo "Wallpaper dir not found: $WALLPAPER_DIR" >&2
    exit 1
  fi

  for cmd in magick heif-dec; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      echo "Required: $cmd (install ImageMagick + libheif-tools)" >&2
      exit 1
    fi
  done
}

require_inputs
cd "$WALLPAPER_DIR"

extracted=0
skipped=0
single=0
failed=()
tmp_prefix="$(mktemp -d)/heic"

trap 'rm -rf "$(dirname "$tmp_prefix")"' EXIT

# extract_frames <name>: <name>-0.png and <name>-1.png from <name>.heic.
# heif-dec writes 1-indexed (-1, -2). Our convention is 0-indexed: light =
# frame 0, dark = frame 1.
extract_frames() {
  local tmp="${tmp_prefix}-$1"
  heif-dec -d ffmpeg "$1.heic" "${tmp}.png" >/dev/null 2>&1 || return 1
  [[ -f "${tmp}-1.png" && -f "${tmp}-2.png" ]] || return 1
  mv "${tmp}-1.png" "$1-0.png"
  mv "${tmp}-2.png" "$1-1.png"
}

# process_heic <name>: extract its frames unless they are there, it has only
# one, or this is a dry run; count what happened.
process_heic() {
  local name="$1" frames
  if [[ $FORCE -eq 0 && -f "${name}-0.png" && -f "${name}-1.png" ]]; then
    skipped=$((skipped + 1))
    return 0
  fi

  frames=$(magick identify "${name}.heic" 2>/dev/null | wc -l | tr -d ' ')
  if [[ "$frames" -lt 2 ]]; then
    single=$((single + 1))
  elif [[ $DRY_RUN -eq 1 ]]; then
    echo "would extract: $name (frames=$frames)"
  elif extract_frames "$name"; then
    extracted=$((extracted + 1))
    echo "  + $name"
  else
    failed+=("$name")
  fi
}

for f in *.heic; do
  [[ -e "$f" ]] || continue
  process_heic "${f%.heic}"
done

echo "---"
echo "extracted: $extracted  skipped (already have PNGs): $skipped  single-frame: $single  failed: ${#failed[@]}"
if [[ ${#failed[@]} -gt 0 ]]; then
  printf '  ! %s\n' "${failed[@]}"
  exit 1
fi
