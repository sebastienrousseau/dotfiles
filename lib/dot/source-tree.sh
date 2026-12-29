#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Which dotfiles tree a script outside the command line reads its data from.
# Sourced by scripts/theme/{switch,wallpaper-sync,rebuild-themes}.sh; inherits
# set -euo pipefail. Bash 3.2 compatible; defines functions only.

[[ -n "${_DOT_SOURCE_TREE_LOADED:-}" ]] && return 0
_DOT_SOURCE_TREE_LOADED=1

## dot_source_tree — Print the dotfiles tree a script reads.
## Usage: dot_source_tree <own-tree>
## Checks (in order): $CHEZMOI_SOURCE_DIR, $DOTFILES_DIR, <own-tree> when mise
## installed it, ~/.dotfiles, ~/.local/share/chezmoi. Beside a mise install,
## ~/.dotfiles is a checkout that chezmoi does not read.
## Exit: 1 when there is none.
dot_source_tree() {
  local dir own=""
  case "$1" in
    */installs/github-sebastienrousseau-dotfiles/*) own="$1" ;;
  esac
  for dir in "${CHEZMOI_SOURCE_DIR:-}" "${DOTFILES_DIR:-}" "$own" "$HOME/.dotfiles" "$HOME/.local/share/chezmoi"; do
    if [[ -n "$dir" && -d "$dir" ]]; then
      printf '%s\n' "$dir"
      return 0
    fi
  done
  return 1
}
