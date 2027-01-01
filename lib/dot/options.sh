#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/names.sh; inherits set -euo pipefail
#
# The one check of a command's options (ADR-020 N18). A command that does not
# know an option must not run without it: a mistyped `--dry-run` would do the
# very thing it was meant to preview. Each plugin's manifest declares the
# options of its commands, so nothing has to be repeated in a handler.
#
# Four options are every command's: --quiet, --plain, --no-color and
# --no-motion. They become variables that lib/dot/ui.sh and the programs dot
# starts read, and are taken out of the words, so no handler has to know them.
# A command that declares one of them itself gets the word as well.

# _dot_common_option WORD: set what a common option means; false for another
# word.
_dot_common_option() {
  case "$1" in
    -q | --quiet) export DOT_QUIET=1 DOTFILES_SHOW_LOGO=0 ;;
    --plain) export DOTFILES_NO_TUI=1 NO_COLOR=1 ;;
    --no-color) export NO_COLOR=1 ;;
    --no-motion) export DOTFILES_NO_MOTION=1 ;;
    *) return 1 ;;
  esac
}

# _dot_only_common COMMAND WORD: set what a common option means; true when
# COMMAND does not declare it as well.
_dot_only_common() {
  local rc=1
  ! _dot_common_option "$2" || rc=0
  [[ "$2" != -?* ]] || ! _dot_flag_known "$1" "$2" || rc=1
  return "$rc"
}

# _dot_take_common COMMAND ARG...: set _KEPT to the ARGs without the common
# options. What follows `--`, the value of an option, the words COMMAND hands
# to another program and an option it declares itself stay as they are.
_dot_take_common() {
  local key="$1" passes=""
  shift
  ! _dot_record pass "$key" || passes="${_REC%%|*}"
  _KEPT=() _FLAG_TAKES=""
  while (($#)); do
    if [[ -n "$_FLAG_TAKES" ]]; then # $1 is the value of the option before it
      _FLAG_TAKES="" _KEPT+=("$1")
    elif [[ "$1" == -- || ("$passes" == words && "$1" != -?*) ]]; then
      _KEPT+=("$@")
      return 0
    elif ! _dot_only_common "$key" "$1"; then
      _KEPT+=("$1")
    fi
    shift
  done
}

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
  if [[ $_DOT_TABLE =~ $re ]]; then
    [[ "$2" == *=* ]] || _FLAG_TAKES="${BASH_REMATCH[1]}"
    return 0
  fi
  _dot_record run "$1 $name" # an option that is part of a spelling
}

# _dot_check_options COMMAND ARG...: exit 64, before anything runs, at an
# option COMMAND does not declare, and at one without its value. What follows
# `--` is no option. A command with a pass record hands words to another
# program: all its options, which that program checks, or what follows its
# first word.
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
        if [[ -n "$_FLAG_TAKES" ]]; then
          (($# > 1)) || {
            echo "dot: '$1' needs a value: $_FLAG_TAKES; run 'dot help $key' [dot.cli.E0005]" >&2
            exit 64
          }
          shift
        fi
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

# _dot_builtin_words help|version WORD...: set _WORDS to the words without
# the common options.
_dot_builtin_words() {
  _dot_take_common "$@"
  _WORDS=("$1" ${_KEPT[@]+"${_KEPT[@]}"})
}

# _dot_check_words DOMAIN WORD...: take the common options out of what
# _dot_resolve chose (a command, spelled out or a default verb, or the
# domain's own route), check the others, and set _WORDS to what is left.
_dot_check_words() {
  local used="$_RUN_USED" n="$_RUN_USED" key="$_CMD_SPELLED"
  ((n > 0)) || n=1
  if [[ -z "$key" ]]; then
    _dot_domain_command "$1"
    key="$_BEST"
  fi
  _dot_take_common "$key" "${@:n+1}"
  set -- "${@:1:n}" ${_KEPT[@]+"${_KEPT[@]}"}
  _WORDS=("$@")
  if [[ -n "$_CMD_SPELLED" ]]; then
    [[ -n "$_CMD_KEY" ]] || used="$_CMD_LEN" # an option is part of the spelling
    _dot_check_options "$_CMD_SPELLED" "${@:used+1}"
  elif [[ "${2:-}" == -* ]]; then
    _dot_check_options "$key" "${@:2}"
  fi
}
