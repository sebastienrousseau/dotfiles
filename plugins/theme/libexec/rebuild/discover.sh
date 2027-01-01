#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Finding the wallpapers for `dot theme rebuild`: the user's own folder, and
# with DOTFILES_THEME_SYSTEM=1 the images of the operating system. Fills
# WALLPAPERS and WP_SOURCE.
# Sourced by plugins/theme/libexec/rebuild-themes.sh; inherits set -euo pipefail.
# That script starts itself again under bash 4 or newer (its BASH_VERSINFO
# check), so arrays with names work here.

# Explicit empty init: with no wallpapers at all, ${#WALLPAPERS[@]} on a
# never-assigned `declare -A` trips `set -u` and the rebuild died before
# writing the fallback themes.
declare -A WALLPAPERS=() # name -> path (custom overrides system)
declare -A WP_SOURCE=()  # name -> "system" | "custom"

# _rt_register <name> <path> <source>: add or replace a wallpaper.
_rt_register() {
  WALLPAPERS["$1"]="$2"
  WP_SOURCE["$1"]="$3"
}

# _rt_register_new <name> <path> <source>: add it unless already known.
_rt_register_new() {
  if [[ -z "${WALLPAPERS[$1]+x}" ]]; then
    _rt_register "$@"
  fi
}

# _rt_unsafe <file>: true, with a note naming the file, when its path holds
# a control character, ", $ or a backtick. Such a name would end a TOML
# string or reach a shell or AppleScript as code further down the line.
_rt_unsafe() {
  [[ "$1" == *[[:cntrl:]\"\$\`]* ]] || return 1
  printf 'Warning: skipping %s: unsafe character in the file name\n' "${1##*/}" >&2
}

_rt_forget() {
  unset "WALLPAPERS[$1]"
  unset "WP_SOURCE[$1]"
}

# macOS system names: lowercase, spaces to dashes, [a-z0-9-] only.
_rt_mac_name() {
  local name
  name="$(echo "$1" | tr '[:upper:]' '[:lower:]' | tr ' ' '-')"
  printf '%s' "${name//[^a-z0-9-]/}"
}

# Normalize to the [a-z0-9-] namespace that themes.toml and the
# `dot theme list` picker regex both require — a raw name with
# spaces/uppercase would generate a section the picker can't match.
_rt_normalize_name() {
  local name
  name="$(echo "$1" | tr '[:upper:]' '[:lower:]' | tr ' _' '--')"
  name="${name//[^a-z0-9-]/}"
  while [[ "$name" == *--* ]]; do name="${name//--/-}"; done
  name="${name#-}"
  printf '%s' "${name%-}"
}

# Remove base wallpapers that have explicit dark/light variants
# e.g. if "big-sur-graphic-dark" exists, remove "big-sur-graphic"
_rt_mac_drop_bases() {
  local name dark light
  for name in "${!WALLPAPERS[@]}"; do
    [[ "${name}" != *-dark && "${name}" != *-light ]] || continue
    dark="${name}-dark" light="${name}-light"
    if [[ -n "${WALLPAPERS[$dark]+x}" || -n "${WALLPAPERS[$light]+x}" ]]; then
      _rt_forget "$name"
    fi
  done
}

discover_macos_system() {
  local sys_dir="${DOTFILES_THEME_SYSTEM_ROOT:-}/System/Library/Desktop Pictures"
  [[ -d "$sys_dir" ]] || return 0

  # Register top-level system wallpapers (will be deduped later if thumbnails have dark/light)
  local file
  for file in "$sys_dir"/*.heic; do
    [[ -f "$file" ]] || continue
    _rt_register "$(_rt_mac_name "$(basename "$file" .heic)")" "$file" system
  done

  # Also check .thumbnails for wallpapers with Dark/Light variants
  local thumb_dir="$sys_dir/.thumbnails"
  [[ -d "$thumb_dir" ]] || return 0
  for file in "$thumb_dir"/*.heic; do
    [[ -f "$file" ]] || continue
    _rt_register_new "$(_rt_mac_name "$(basename "$file" .heic)")" "$file" system
  done
  _rt_mac_drop_bases
}

# One Linux system image. Static system images carry no mode; theme them
# in both modes so they show as a pair (unless the file is already a
# -dark/-light).
_rt_linux_file() {
  local file="$1" name base variant
  ! _rt_unsafe "$file" || return 0
  base="$(basename "$file")"
  name="$(_rt_normalize_name "${base%.*}")"
  [[ -n "$name" ]] || return 0
  if [[ "$name" == *-dark || "$name" == *-light ]]; then
    _rt_register_new "$name" "$file" system
    return 0
  fi
  for variant in dark light; do
    _rt_register_new "${name}-${variant}" "$file" system
  done
}

discover_linux_system() {
  local dir file
  for dir in "${DOTFILES_THEME_SYSTEM_ROOT:-}"/usr/share/{backgrounds,wallpapers}; do
    [[ -d "$dir" ]] || continue
    while IFS= read -r file; do
      _rt_linux_file "$file"
    done < <(find "$dir" -maxdepth 3 -type f \
      \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
      -o -iname '*.heic' -o -iname '*.webp' -o -iname '*.tiff' \) 2>/dev/null | sort)
  done
}

# Dynamic HEIC (multi-frame = light+dark packed in one file): register both
# frames plus the original file (for wallpaper-sync). Sets _rt_dynamic=1
# when <file> is one (not via the status, so errexit still applies here).
_rt_custom_dynamic() {
  local file="$1" name="$2" frame_count
  _rt_dynamic=0
  [[ "$(echo "${file##*.}" | tr '[:upper:]' '[:lower:]')" == "heic" ]] || return 0
  # No magick: treat it as one frame. _rt_check_deps reports the missing
  # tool before any rebuild (under pipefail + errexit the identify pipeline
  # used to end the run with a bare 127), and --list needs no magick.
  command -v magick >/dev/null 2>&1 || return 0
  frame_count="$(magick identify "$file" 2>/dev/null | wc -l | tr -d ' ')"
  [[ "$frame_count" -ge 2 && "$name" != *-dark && "$name" != *-light ]] || return 0
  _rt_register "${name}-light" "${file}[0]" custom
  _rt_register "${name}-dark" "${file}[1]" custom
  _rt_register "$name" "$file" custom-dynamic
  _rt_dynamic=1
}

_rt_custom_file() {
  local file="$1" base name
  [[ -f "$file" ]] || return 0
  ! _rt_unsafe "$file" || return 0
  base="$(basename "$file")"
  name="$(_rt_normalize_name "${base%.*}")"
  [[ -n "$name" ]] || return 0
  _rt_custom_dynamic "$file" "$name"
  [[ "$_rt_dynamic" == 0 ]] || return 0

  # Explicitly-named single-mode variant (foo-dark.jpg / foo-light.jpg):
  # honour the author's mode, register the one variant as-is.
  if [[ "$name" == *-dark || "$name" == *-light ]]; then
    _rt_register "$name" "$file" custom
    return 0
  fi

  # Static single image: theme it in BOTH modes (extract-theme forces
  # the mode from the -dark/-light suffix) so it appears as a light/dark
  # pair in `dot theme list`. Previously a static produced only one
  # variant and paired_families() hid it entirely.
  _rt_register "${name}-dark" "$file" custom
  _rt_register "${name}-light" "$file" custom
}

discover_custom() {
  [[ -d "$CUSTOM_DIR" ]] || return 0
  local file
  # Case-insensitive, wide extension match. The old fixed-glob loop
  # (`*.heic *.jpg *.png`) silently dropped `.jpeg`, `.webp`, `.tiff`
  # and every uppercase variant (`.JPG`, `.HEIC`, …), so those
  # wallpapers never made it into the theme table.
  while IFS= read -r file; do
    _rt_custom_file "$file"
  done < <(find "$CUSTOM_DIR" -maxdepth 1 -type f \
    \( -iname '*.heic' -o -iname '*.jpg' -o -iname '*.jpeg' \
    -o -iname '*.png' -o -iname '*.webp' -o -iname '*.tiff' \) 2>/dev/null | sort)
}

# Remove dynamic base entries (keep only the -dark/-light variants for theme gen)
cleanup_dynamic_entries() {
  for name in "${!WP_SOURCE[@]}"; do
    if [[ "${WP_SOURCE[$name]}" == "custom-dynamic" ]]; then
      _rt_forget "$name"
    fi
  done
}

# Discover in order: system first, custom overrides. DOTFILES_THEME_SYSTEM_ROOT
# prefixes the system wallpaper paths (a chroot or a test tree). System (OS-shipped)
# wallpapers are opt-in — most users only want themes from their own
# wallpapers. Enable the ~100 built-in ones with DOTFILES_THEME_SYSTEM=1.
_rt_discover() {
  if [[ "${DOTFILES_THEME_SYSTEM:-0}" == "1" ]]; then
    case "$(uname -s)" in
      Darwin) discover_macos_system ;;
      Linux) discover_linux_system ;;
    esac
  fi
  discover_custom
  cleanup_dynamic_entries
}
