#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/ui.sh, whose primitives it uses; inherits set -euo pipefail.
#
# The one question before a change. Every command that asks whether to go
# ahead asks here, so that they all agree on what counts as a yes. Modelled
# in proofs/Dotfiles/Consent.lean.
#
# Bash 3.2 compatible (macOS /bin/bash).

## ui_can_ask — true when a person is at a terminal that shows the question; never in CI or with DOTFILES_NONINTERACTIVE=1.
ui_can_ask() {
  [[ -t 0 && (-t 1 || -t 2) && "${DOTFILES_NONINTERACTIVE:-0}" != "1" && -z "${CI:-}" ]]
}

## ui_gum_menu_ok — true when gum may draw a menu: it is installed, and neither --plain nor DOTFILES_ACCESSIBILITY=1 asks for plain words.
ui_gum_menu_ok() {
  [[ "${DOTFILES_NO_TUI:-0}" != "1" && "${DOTFILES_ACCESSIBILITY:-0}" != "1" ]] && command -v gum >/dev/null 2>&1
}

# _ui_read_answer QUESTION y|n [SECONDS]: 0 yes, 1 no, 2 no answer in time or
# the end of the input. Shown on stderr, or on stdout when only that is a
# terminal.
_ui_read_answer() {
  local hint="y/N" answer="" to=2
  local -a limit=()
  [[ "$2" == n ]] || hint="Y/n"
  [[ -t 2 ]] || to=1
  [[ -z "${3:-}" ]] || limit=(-t "$3")
  printf '  %s [%s] ' "$1" "$hint" >&"$to"
  if ! read -r ${limit[@]+"${limit[@]}"} answer; then
    printf '\n' >&"$to"
    return 2
  fi
  case "${answer:-$2}" in
    [Yy] | [Yy][Ee][Ss]) return 0 ;;
    *) return 1 ;;
  esac
}

# _ui_gum_answer QUESTION y|n [SECONDS]: the same, asked by gum, which selects
# Yes unless told otherwise. Ctrl-C, or a gum that fails, is no answer.
_ui_gum_answer() {
  local rc=0 selected=true
  [[ "$2" == y ]] || selected=false
  gum confirm --default="$selected" ${3:+--timeout="$3s"} "$1" || rc=$?
  ((rc <= 1)) || rc=2
  return "$rc"
}

## ui_confirm <question> [y|n] [agreed] [preview] [seconds] — ask yes or no: 0 is yes, 1 is no, 2 that nobody answered, 3 that this is a preview; only 0 may change something.
# The default (y) is what Enter means; where nobody can press it, the answer
# is 2. agreed is 1 when the command was told not to ask (--yes, --force),
# preview when it was told to change nothing (--dry-run), which wins.
ui_confirm() {
  local question="${1:?}" default=n
  case "${2:-y}" in [Yy]*) default=y ;; esac
  [[ "${4:-0}" != "1" ]] || return 3
  [[ "${3:-0}" != "1" ]] || return 0
  ui_can_ask || return 2
  ui_init
  if _ui_has_gum && [[ -t 2 ]]; then
    _ui_gum_answer "$question" "$default" "${5:-}"
  else
    _ui_read_answer "$question" "$default" "${5:-}"
  fi
}

## ui_not_agreed <status> <option> — what a status of ui_confirm other than 0 means: say so, name the option that does not ask; false when nobody answered.
ui_not_agreed() {
  case "$1" in
    1) ui_info "Cancelled: nothing was changed" ;;
    2)
      ui_err "No answer: nothing was changed. To go ahead without being asked, add $2"
      return 1
      ;;
  esac
}
