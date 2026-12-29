#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# terminal.sh: run a command as a person at a terminal would, with pty_run.py.

# at_terminal ANSWERS COMMAND [ARG...]: run COMMAND on a pseudo-terminal and
# type each word of ANSWERS at the next "[y/N]"; "enter" types nothing but
# Enter, "end" is Ctrl-D. Prints what the terminal showed, without carriage
# returns; its status is the command's. A terminal in CI is no terminal to
# dot, so CI is unset, and neither is TERM=dumb, which a job without a
# terminal has (a COMMAND can set it itself); the host's gum, which asks in
# its own way, stays out (a COMMAND that empties the environment sets
# DOTFILES_ACCESSIBILITY itself).
at_terminal() {
  local answer rc=0 out
  local -a keys=()
  for answer in $1; do
    case "$answer" in
      enter) answer='\r' ;;
      end) answer='\x04' ;;
      *) answer="$answer\\r" ;;
    esac
    keys+=(--after "${AT_PROMPT:-/N] }" --send "$answer")
  done
  shift
  out="$(env -u CI -u DOTFILES_NONINTERACTIVE TERM=xterm DOTFILES_ACCESSIBILITY="${DOTFILES_ACCESSIBILITY:-1}" python3 "${REPO_ROOT:?}/tests/framework/pty_run.py" \
    ${keys[@]+"${keys[@]}"} -- "$@" 2>&1)" || rc=$?
  printf '%s\n' "${out//$'\r'/}"
  return "$rc"
}
