#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# `dot cli remove <part>` and `dot cli install <part>` for the parts that come
# with dot, such as ai: they switch one off and on, and install fetches one that
# is not here (part-fetch.sh). What is off is not in the
# command table, so its commands, help and completions are gone and nothing of
# it is read at the start of dot. Its files, settings and data stay.
#
# The names are in ~/.config/dot/parts-off, one on a line; lib/dot/names.sh
# reads them (proofs/Dotfiles/Parts.lean).

set -euo pipefail

VERB="${1:-}"
case "$VERB" in
  install | remove | list) shift ;;
  *)
    echo "dot: 'dot cli $VERB' is not a command; run 'dot help cli'" >&2
    exit 127
    ;;
esac
ARGS=("$@")
set --
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK="${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}"
# shellcheck source=../../../lib/dot/ui.sh disable=SC1091
source "$SDK/ui.sh"
# shellcheck source=../../../lib/dot/sdk.sh disable=SC1091
source "$SDK/sdk.sh"
# shellcheck source=../../../lib/dot/names.sh disable=SC1091
source "$SDK/names.sh"
# shellcheck source=../../../lib/dot/whole-file.sh disable=SC1091
source "$SDK/whole-file.sh"

# parts_args ARGS...: set NAME and YES.
parts_args() {
  local arg
  NAME="" YES=0
  for arg in "$@"; do
    case "$arg" in
      --yes | -y) YES=1 ;;
      --dry-run | -n) YES=0 ;;
      *)
        [[ -z "$NAME" ]] || dot_usage_error "unexpected argument '$arg'" "dot cli $VERB <name> [--yes|--dry-run]"
        NAME="$arg"
        ;;
    esac
  done
}

# parts_write NAME...: these are off. No name, no file.
parts_write() {
  if [[ $# -eq 0 ]]; then
    rm -f -- "$_DOT_PARTS_FILE" && return 0
  else
    dot_write_whole --replace "$_DOT_PARTS_FILE" printf '%s\n' "$@" && return 0
  fi
  ui_err "$NAME" "could not write $_DOT_PARTS_FILE; nothing changed"
  return 1
}

parts_remove() {
  if _dot_part_needed "$NAME"; then
    ui_err "$NAME" "dot itself needs it, so it stays"
    return 1
  elif [[ "$_DOT_PARTS_OFF" == *" $NAME "* ]]; then
    ui_ok "$NAME" "is off already"
    return 0
  fi
  ui_info "Switch off" "dot $NAME: its commands, help and completions; its files, settings and data stay"
  if [[ "$YES" != 1 ]]; then
    ui_info "Preview only" "rerun with --yes to switch it off"
    return 0
  fi
  # shellcheck disable=SC2086 # the names are words
  parts_write $_DOT_PARTS_OFF "$NAME" || return 1
  ui_ok "$NAME" "is off; 'dot cli install $NAME --yes' brings it back"
}

parts_install() {
  local name
  local -a rest=()
  if [[ ! -f "$SCRIPT_DIR/../../$NAME/dot-plugin.toml" ]]; then
    # shellcheck source=part-fetch.sh disable=SC1091
    source "$SCRIPT_DIR/part-fetch.sh"
    parts_install_missing || return 1
    # One that was switched off before is on again too.
    [[ "$YES" == 1 && "$_DOT_PARTS_OFF" == *" $NAME "* ]] || return 0
  fi
  if [[ "$_DOT_PARTS_OFF" != *" $NAME "* ]]; then
    ui_ok "$NAME" "comes with dot, and is on"
    return 0
  elif [[ "$YES" != 1 ]]; then
    ui_info "Switch on" "dot $NAME"
    ui_info "Preview only" "rerun with --yes to switch it on"
    return 0
  fi
  for name in $_DOT_PARTS_OFF; do
    [[ "$name" == "$NAME" ]] || rest+=("$name")
  done
  parts_write ${rest[@]+"${rest[@]}"} || return 1
  ui_ok "$NAME" "is on"
}

parts_list() {
  local name
  for name in $_DOT_PARTS_OFF; do
    ui_info "$name" "off; 'dot cli install $name --yes' brings it back"
  done
}

parts_args ${ARGS[@]+"${ARGS[@]}"}
_dot_parts_off
"parts_$VERB"
