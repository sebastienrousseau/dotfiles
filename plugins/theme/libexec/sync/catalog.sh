#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Which themes there are: the ones the release ships, and the ones made from
# the user's own wallpapers. `dot theme rebuild` keeps the user's in a file of
# their own, so an upgrade, which replaces the release, does not take them
# away, and a checkout stays clean. Readers get one file with both.
#
# The templates do the same in defaults/.chezmoitemplates/theme-subset.
# Sourced by plugins/theme/libexec/{switch,wallpaper-sync,rebuild-themes}.sh and
# plugins/theme/libexec/dot-theme-sync; inherits set -euo pipefail. Bash 3.2 compatible.

[[ -n "${_DOT_THEME_CATALOG_LOADED:-}" ]] && return 0
_DOT_THEME_CATALOG_LOADED=1

## dot_theme_own_file — Print the path of the user's own themes.
dot_theme_own_file() { printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/themes.toml"; }

# _dot_theme_merge <shipped> <own> <what they are>: both files, without each
# shipped theme that the user has made their own version of.
_dot_theme_merge() {
  printf '%s\n' "$3"
  awk '
    /^\[themes\./ { name = $0; sub(/^\[themes\./, "", name); sub(/[].].*/, "", name) }
    FNR == NR { if (name != "") own[name] = 1; next }
    FNR == 1 { name = "" }
    !(name in own)
  ' "$2" "$1"
  printf '\n'
  cat "$2"
}

## dot_theme_catalog — Print the path of the file that holds every theme.
## Usage: dot_theme_catalog <shipped-themes.toml>
## The shipped file itself while the user has no themes of their own, else a
## merged copy in the cache, made again when either file changed: by content, as
## bash 3.2 compares times in whole seconds, and an older release has older files.
dot_theme_catalog() {
  local shipped="$1" own merged is was=""
  own="$(dot_theme_own_file)"
  if [[ ! -s "$own" || ! -f "$shipped" ]]; then
    printf '%s\n' "$shipped"
    return 0
  fi
  merged="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/themes.toml"
  is="# themes of $(cksum "$shipped" "$own" | tr '\n' ' ')"
  [[ ! -f "$merged" ]] || IFS= read -r was <"$merged" || true
  if [[ "$is" != "$was" ]]; then
    if ! { mkdir -p "${merged%/*}" && _dot_theme_merge "$shipped" "$own" "$is" >"$merged.$$" && mv -f "$merged.$$" "$merged"; } 2>/dev/null; then
      printf 'Warning: your own themes are left out: %s cannot be written\n' "$merged" >&2
      rm -f "$merged.$$"
      merged="$shipped"
    fi
  fi
  printf '%s\n' "$merged"
}
