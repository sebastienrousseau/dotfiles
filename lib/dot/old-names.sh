#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by names.sh when an old name is typed: `dot secrets`, or an old
# word of a domain, `dot ai dashboard`. Few command lines hold one, so the
# others do not pay for reading this. Uses the command table of names.sh.

# _dot_version_ge A B: true when dotted version A is at least B.
_dot_version_ge() {
  local IFS=. i
  # shellcheck disable=SC2206 # split on dots on purpose
  local -a a=($1) b=($2)
  for i in 0 1 2; do
    ((${a[i]:-0} > ${b[i]:-0})) && return 0
    ((${a[i]:-0} < ${b[i]:-0})) && return 1
  done
  return 0
}

# _dot_old_used NAME WORD...: the words typed start with NAME, an old name of
# the table (an alias record). A deprecated one warns and runs until its
# release; from then on, as for a removed one, nothing runs and dot exits
# 127. Sets _NAME_TARGET and _NAME_UNTIL.
_dot_old_used() {
  local name="$1" kind
  shift
  _dot_record alias "$name" || return 0
  kind="${_REC%%|*}" _REC="${_REC#*|}"
  _NAME_TARGET="${_REC%%|*}" _NAME_UNTIL="${_REC#*|}"
  if [[ "$kind" == removed ]] || _dot_version_ge "$VERSION" "$_NAME_UNTIL"; then
    printf "dot: 'dot %s' was removed; use 'dot %s' [dot.cli.E0002]\n" "$name" "$_NAME_TARGET" >&2
    exit 127
  fi
  _dot_longest leg "$@" # the spelling of this exact invocation, if any
  _dot_warn_deprecated "$name" "${_BEST:-$_NAME_TARGET}" "$*"
}

# _dot_warn_deprecated NAME NEW ARGS: tell the user once per shell session.
# Help (-h, --help) warns without recording it: help writes nothing.
_dot_warn_deprecated() {
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/dot/cli/deprecated" seen=""
  local mark="$dir/${PPID:-0}"
  [[ -f "$mark" ]] && seen="$(<"$mark")"
  case $'\n'"$seen"$'\n' in *$'\n'"$1"$'\n'*) return 0 ;; esac
  printf "dot: 'dot %s' is deprecated; use 'dot %s' (it stops working in %s)\n" \
    "$1" "$2" "$_NAME_UNTIL" >&2
  case " $3 " in *" --help "* | *" -h "*) return 0 ;; esac
  # One marker per shell; markers of shells gone since yesterday are pruned.
  find "$dir" -type f -mtime +0 -delete 2>/dev/null || true
  mkdir -p "$dir" 2>/dev/null && printf '%s\n' "$1" >>"$mark" 2>/dev/null
  return 0
}
