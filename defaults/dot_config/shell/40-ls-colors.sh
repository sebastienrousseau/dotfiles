#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by dot_zshrc.tmpl / dot_bashrc; inherits set -euo pipefail from the caller.

# Set ls colors with GNU/BSD detection and caching
# GNU coreutils: LS_COLORS via dircolors
# BSD/macOS: LSCOLORS + CLICOLOR

_dircolors_cache="${XDG_CACHE_HOME:-$HOME/.cache}/shell/dircolors.sh"

_dircolors_cached_eval() {
  local cmd="$1"
  shift
  # $2 is ~/.config/dircolors, if any: the colours of an older one are stale.
  if [ ! -s "$_dircolors_cache" ] || [ "${2:-}" -nt "$_dircolors_cache" ]; then
    mkdir -p "${_dircolors_cache%/*}" 2>/dev/null
    # A read-only home keeps nothing: ask in every shell.
    if [ ! -w "${_dircolors_cache%/*}" ]; then
      eval "$("$cmd" "$@" 2>/dev/null)"
      return
    fi
    # `>|`: the safety layer has set noclobber.
    "$cmd" "$@" >|"$_dircolors_cache" 2>/dev/null
  fi
  # shellcheck disable=SC1090
  . "$_dircolors_cache"
}

# GNU's own blocks, like blue on green, can hardly be read in most themes. A
# colour reversed is a block that reads as well as the colour does on the
# terminal's ground. Where a name comes twice, the last one counts.
_ls_blocks="pi=33:bd=01;33:cd=01;33:or=01;31:su=07;31:sg=07;33:tw=07;32:ow=07;34:st=07;34:"

if command -v dircolors >/dev/null 2>&1; then
  if [ -f "${XDG_CONFIG_HOME:-$HOME/.config}/dircolors" ]; then
    _dircolors_cached_eval dircolors -b "${XDG_CONFIG_HOME:-$HOME/.config}/dircolors"
  else
    _dircolors_cached_eval dircolors -b
    export LS_COLORS="${LS_COLORS%:}:$_ls_blocks"
  fi
else
  case "$(uname -s 2>/dev/null)" in
    Darwin*)
      export CLICOLOR=1
      export LSCOLORS="ExFxCxDxBxDxDxGxGxCxCx"
      if command -v gdircolors >/dev/null 2>&1; then
        _dircolors_cached_eval gdircolors -b
        export LS_COLORS="${LS_COLORS%:}:$_ls_blocks"
      fi
      ;;
  esac
fi

unset -f _dircolors_cached_eval
unset _dircolors_cache _ls_blocks

# Ensure LS_COLORS is set for Zsh completion when only LSCOLORS exists
if [ -z "${LS_COLORS:-}" ] && [ -n "${LSCOLORS:-}" ]; then
  export LS_COLORS=""
fi
