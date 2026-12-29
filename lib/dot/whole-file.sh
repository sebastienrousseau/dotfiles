#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Write a file whole or not at all, and never over one that is there
# (proofs/Dotfiles/Whole.lean).
# Sourced by backup.sh, snapshot.sh and seal.sh; inherits set -euo pipefail
#
#   dot_write_whole [--replace] FILE COMMAND...
#
# FILE gets what COMMAND prints, once COMMAND has succeeded and printed
# something. Until then it has another name, .<name>.part.XXXXXX beside FILE, so
# that a run that was cut short leaves nothing that looks finished. Only the
# owner may read it. COMMAND runs in a subshell. Status: 0 written, 1 not
# written, 2 nothing was run or written because FILE is there; --replace
# takes its place.

[[ "${_DOT_WHOLE_FILE_LOADED:-0}" == "1" ]] && return 0
_DOT_WHOLE_FILE_LOADED=1

_dot_is_there() { [[ -e "$1" || -L "$1" ]]; }

# _dot_place_new PART FILE: give PART the name FILE unless something has it.
# ln does both in one step; where a disk has no hard links, mv is next best.
_dot_place_new() {
  ! _dot_is_there "$2" || return 2
  ln "$1" "$2" 2>/dev/null && return 0
  ! _dot_is_there "$2" || return 2
  mv "$1" "$2"
}

# _dot_make_whole REPLACE FILE COMMAND...: run COMMAND and place what it made.
# It ends the shell it runs in, dot_write_whole's own.
_dot_make_whole() {
  local replace="$1" file="$2" part
  shift 2
  mkdir -p "$(dirname "$file")" || exit 1
  # mktemp gives the part to its owner alone, and FILE is the part.
  part="$(mktemp "$(dirname "$file")/.$(basename "$file").part.XXXXXX")" || exit 1
  # shellcheck disable=SC2064 # the part's name as it is now
  trap "$(printf 'rm -f %q' "$part")" EXIT
  trap 'exit 1' HUP INT TERM
  "$@" >"$part" && [[ -s "$part" ]] || exit 1
  if [[ "$replace" == 1 ]]; then
    mv "$part" "$file" || exit 1
  else
    _dot_place_new "$part" "$file"
  fi
}

# dot_write_whole [--replace] FILE COMMAND... — write what COMMAND prints to FILE,
# whole or not at all (see the top of this file).
dot_write_whole() (
  replace=0
  if [[ "$1" == --replace ]]; then
    replace=1
    shift
  fi
  file="$1"
  shift
  [[ ! -d "$file" ]] || exit $((2 - replace))
  [[ "$replace" == 1 ]] || ! _dot_is_there "$file" || exit 2
  _dot_make_whole "$replace" "$file" "$@"
)
