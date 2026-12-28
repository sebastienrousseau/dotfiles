#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/names.sh; inherits set -euo pipefail
#
# The one check of a command's options (ADR-020 N18). A command that does not
# know an option must not run without it: a mistyped `--dry-run` would do the
# very thing it was meant to preview. Each plugin's manifest declares the
# options of its commands, so nothing has to be repeated in a handler.

# _dot_flag_known COMMAND OPTION: the command's manifest declares the option.
# Sets _FLAG_TAKES to what the value after it is called; empty when none is.
_dot_flag_known() {
  local LC_ALL=C name="${2%%=*}" re
  _FLAG_TAKES=""
  case "$name" in -h | --help | -v | --verbose) return 0 ;; esac
  [[ "$name" =~ ^--?[A-Za-z0-9][A-Za-z0-9-]*$ ]] || return 1
  if [[ "$name" == --* ]]; then
    re=$'\n'"flag\|$1\|${name#--}\|[^|]*\|([^|]*)\|"
  else
    re=$'\n'"flag\|$1\|[^|]*\|${name#-}\|([^|]*)\|"
  fi
  if [[ "$_DOT_TABLE" =~ $re ]]; then
    [[ "$2" == *=* ]] || _FLAG_TAKES="${BASH_REMATCH[1]}"
    return 0
  fi
  _dot_record run "$1 $name" # an option that is part of a spelling
}

# _dot_check_options COMMAND ARG...: exit 64, before anything runs, at an
# option COMMAND does not declare. What follows `--` is no option. A command
# with a pass record hands words to another program: all its options, which
# that program checks, or what follows its first word.
_dot_check_options() {
  local key="$1" passes=""
  shift
  ! _dot_record pass "$key" || passes="${_REC%%|*}"
  [[ "$passes" != options ]] || return 0
  while (($#)); do
    case "$1" in
      --) return 0 ;;
      -?*)
        _dot_flag_known "$key" "$1" || {
          echo "dot: unknown option '$1' for 'dot $key'; run 'dot help $key' [dot.cli.E0004]" >&2
          exit 64
        }
        [[ -z "$_FLAG_TAKES" || $# -eq 1 ]] || shift
        ;;
      *) [[ "$passes" != words ]] || return 0 ;;
    esac
    shift
  done
}

# _dot_domain_command DOMAIN: the command whose options the domain word alone
# takes, in _BEST: the one its manifest names, else its default verb, else
# the domain itself, which declares none.
_dot_domain_command() {
  local verb=""
  if _dot_record opt "$1" || _dot_record dom "$1"; then verb="${_REC%%|*}"; fi
  _BEST="$1"
  ! _dot_record cmd "$1 $verb" || _BEST="$1 $verb"
}

# _dot_check_words DOMAIN WORD...: check the options of what _dot_resolve
# chose: a command, spelled out or a default verb, or the domain's own route.
_dot_check_words() {
  local used="$_RUN_USED"
  if [[ -n "$_CMD_SPELLED" ]]; then
    [[ -n "$_CMD_KEY" ]] || used="$_CMD_LEN" # an option is part of the spelling
    _dot_check_options "$_CMD_SPELLED" "${@:used+1}"
  elif [[ "${2:-}" == -* ]]; then
    _dot_domain_command "$1"
    _dot_check_options "$_BEST" "${@:2}"
  fi
}
