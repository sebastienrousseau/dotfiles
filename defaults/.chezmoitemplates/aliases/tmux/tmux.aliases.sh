# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# 🆃🅼🆄🆇 🅰🅻🅸🅰🆂🅴🆂

if command -v 'tmux' >/dev/null; then
  # Basic commands
  tm() {
    if ! tmux has-session 2>/dev/null; then
      # Start a detached session (tmux reads its own config), then attach
      tmux new-session -d
      tmux attach
    else
      tmux "$@"
    fi
  } # Start tmux

  alias tma='tmux attach-session'     # Attach to last session
  alias tmat='tmux attach-session -t' # Attach to specific session

  # Session management
  # Kill your other sessions. One that holds an AI agent stays: its name begins
  # with three capitals and a dash, or dot marked it.
  tmks() {
    local current
    current="$(tmux display-message -p '#{session_id}')" || return
    tmux list-sessions -F '#{session_id} #{@dot_agent}#{@dot_agent_bin} #{session_name}' |
      awk -v me="$current" '$1 != me && $0 !~ /^[^ ]+ [^ ]/ && $0 !~ /^[^ ]+  [A-Z][A-Z][A-Z]-/ { print $1 }' |
      while IFS= read -r id; do tmux kill-session -t "$id"; done
  }
  alias tmka='tmux kill-server'  # Kill all sessions (server)
  alias tml='tmux list-sessions' # List all sessions

  # Creating sessions
  alias tmn='tmux new-session'    # New unnamed session
  alias tms='tmux new-session -s' # New named session

  # Configuration
  alias tmr='tmux source-file "${XDG_CONFIG_HOME:-$HOME/.config}/tmux/tmux.conf"' # Reload config

  # Windows and panes
  alias tmls='tmux list-windows' # List windows
  alias tmlp='tmux list-panes'   # List panes

  # Status information
  alias tmi='tmux info' # Show tmux info
fi
