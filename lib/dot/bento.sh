#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# The card `dot top` prints, and a shell started with DOTFILES_ARTIFACT_MODE=1:
# facts read from this machine when it is drawn, and nothing it did not read.

set -euo pipefail

# shellcheck source-path=SCRIPTDIR source=ui.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ui.sh"

# _bento_os: the system's name.
_bento_os() {
  if [[ "$(uname -s)" == Darwin ]]; then
    printf 'macOS'
  elif grep -qiE '(microsoft|wsl)' /proc/sys/kernel/osrelease 2>/dev/null; then
    printf 'WSL'
  else
    uname -s
  fi
}

# _bento_mode: the agent mode `dot agent mode set` chose; nothing before.
_bento_mode() {
  sed -n 's/^DOT_AGENT_PROFILE=//p' "${AGENT_STATE_FILE:-$HOME/.config/dotfiles/agent-mode.env}" 2>/dev/null | tail -n 1
}

# _bento_row <name> <value>: one line, when there is a value.
_bento_row() {
  [[ -z "$2" ]] || ui_kv "$1" "$2"
}

_dotfiles_bento_render() {
  ui_init
  printf '\n  %sD O T F I L E S%s  [v0.2.577]\n\n' "$BOLD$CYAN" "$NORMAL"
  _bento_row Platform "$(id -un)@$(uname -n) ($(_bento_os) $(uname -m))"
  _bento_row Shell "${SHELL##*/}"
  _bento_row Theme "${DOTFILES_THEME:-}"
  _bento_row "Agent mode" "$(_bento_mode)"
  printf '\n'
}

_dotfiles_bento_render
