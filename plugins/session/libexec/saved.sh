#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/session/dot-session; inherits set -euo pipefail.
#
# What `dot session restore` starts again. `dot session new` keeps each
# session's folder and command in $XDG_STATE_HOME/dot/session/saved/<name>,
# NUL-separated and readable by you only; `dot session stop` forgets it. What
# is left without a live terminal ended by itself, by a crash or a reboot.

_saved_dir() { printf '%s' "${XDG_STATE_HOME:-$HOME/.local/state}/dot/session/saved"; }

# saved_keep NAME CWD [COMMAND...]: whole or not at all: what is left of a
# command on a full disk is another command.
saved_keep() (
  dir="$(_saved_dir)" name="$1"
  shift
  umask 077 && mkdir -p "$dir" && new="$(mktemp "$dir/.new.XXXXXX")" || exit
  printf '%s\0' "$@" >"$new" && mv -f "${new:?}" "${dir:?}/$name" || {
    rm -f "${new:?}"
    exit 1
  }
)

# saved_forget NAME: true when there was one.
saved_forget() {
  local file
  file="$(_saved_dir)/$1"
  [[ -f "$file" ]] && rm -f "$file"
}

# _saved_read NAME: set SAVED to its folder and command.
_saved_read() {
  local word
  SAVED=()
  while IFS= read -r -d '' word; do SAVED+=("$word"); done <"$(_saved_dir)/$1"
  ((${#SAVED[@]} > 0))
}

# _saved_lost NAMES: the saved sessions with no live terminal among NAMES.
_saved_lost() {
  local file name
  for file in "$(_saved_dir)"/*; do
    name="${file##*/}"
    [[ -f "$file" ]] && dot_rt_name_ok "$name" || continue
    grep -qxF -e "$name" <<<"$1" || printf '%s\n' "$name"
  done
}

# _saved_args ARGS...: set ONLY (a name or empty), YES and DRY.
_saved_args() {
  local arg usage="dot session restore [<name>] [--yes|--dry-run]"
  ONLY="" YES=0 DRY=0
  for arg in "$@"; do
    case "$arg" in
      --yes | -y) YES=1 ;;
      --dry-run | -n) DRY=1 ;;
      *)
        [[ -z "$ONLY" ]] && dot_rt_name_ok "$arg" || dot_usage_error "unexpected argument '$arg'" "$usage"
        ONLY="$arg"
        ;;
    esac
  done
}

# _saved_start BACKEND NAME: start it again where it was.
_saved_start() {
  if ! _saved_read "$2"; then
    ui_err "$2" "its record is empty: dot session stop $2 forgets it" >&2
  elif [[ ! -d "${SAVED[0]}" ]]; then
    ui_err "$2" "not started: ${SAVED[0]} is gone" >&2
  elif dot_rt_start "$1" session "$2" "${SAVED[0]}" ${SAVED[@]+"${SAVED[@]:1}"}; then
    ui_ok "$2" "started: dot session open $2"
    return 0
  else
    ui_err "$2" "could not start" >&2
  fi
  return 1
}

# _saved_show NAMES: each with its folder and command.
_saved_show() {
  local name
  while IFS= read -r name; do
    _saved_read "$name" || SAVED=("?")
    ui_info "$name" "$(printf '%q ' "${SAVED[@]:1}")in ${SAVED[0]}"
  done <<<"$1"
}

# saved_restore BACKEND [NAME] [--yes|--dry-run]
saved_restore() {
  local backend="$1" lost name rc=0
  shift
  _saved_args "$@"
  lost="$(_saved_lost "$(dot_rt_names "$backend")")"
  if [[ -n "$ONLY" ]]; then
    lost="$(grep -xF -e "$ONLY" <<<"$lost")" || {
      ui_err "$ONLY" "nothing to restore: it is live, or was never saved" >&2
      return 1
    }
  fi
  if [[ -z "$lost" ]]; then
    echo "No sessions to restore."
    return 0
  fi
  _saved_show "$lost"
  ui_confirm "Start them again?" n "$YES" "$DRY" || {
    ((DRY)) || echo "Nothing started; --yes starts them without asking."
    return 0
  }
  while IFS= read -r name <&3; do
    _saved_start "$backend" "$name" || rc=1
  done 3<<<"$lost"
  return "$rc"
}
