#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The terminal targets of dot-theme-sync, which sources this file: running
# Ghostty, kitty and tmux reload their config. Uses RELOADED, SKIPPED and the
# output helpers from dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# _ghostty_main_pid: the running Ghostty's PID, or nothing. -o (oldest) is
# GNU pgrep only, so the last two fall back to the first match. On macOS an
# app bundle can expose Ghostty under different process labels, so both the
# executable name and the bundle path are matched.
_ghostty_main_pid() {
  pgrep -x -o ghostty 2>/dev/null ||
    pgrep -x -o Ghostty 2>/dev/null ||
    pgrep -f -o '/Applications/Ghostty\.app/Contents/MacOS/ghostty' 2>/dev/null ||
    pgrep -f -o '/Applications/ghostty\.app/Contents/MacOS/ghostty' 2>/dev/null ||
    pgrep -f -o 'com\.mitchellh\.ghostty' 2>/dev/null ||
    pgrep -x ghostty 2>/dev/null | head -1 ||
    pgrep -x Ghostty 2>/dev/null | head -1 ||
    true
}

# _ghostty_takes_sigusr2 <pid>: whether SIGUSR2 is safe to send. macOS has no
# /proc to ask, and the signal is its only non-interactive path. Elsewhere
# the process must have a handler: the signal's default action ends it.
_ghostty_takes_sigusr2() {
  local sigcgt
  [[ "$(uname -s)" != "Darwin" ]] || return 0
  [[ -r "/proc/$1/status" ]] || return 1
  sigcgt="$(awk '/^SigCgt:/{print $2}' "/proc/$1/status" 2>/dev/null || true)"
  [[ -n "$sigcgt" ]] && ((16#$sigcgt & 0x800))
}

# reload_ghostty: reload Ghostty over DBus, else with SIGUSR2.
reload_ghostty() {
  # Ghostty GTK exposes reload-config via DBus (org.gtk.Actions).
  # This is the most reliable method: SIGUSR1 isn't caught by all builds,
  # and chezmoi's atomic writes bypass inotify file watches.
  if busctl --user call "com.mitchellh.ghostty" "/com/mitchellh/ghostty" \
    org.gtk.Actions Activate "sava{sv}" "reload-config" 0 0 2>/dev/null; then
    RELOADED+=("ghostty")
    _ok "Ghostty" "DBus reload-config"
    return
  fi

  # Fallback: signal the main process directly.
  # Ghostty's documented runtime reload path maps to SIGUSR2.
  local main_pid
  main_pid="$(_ghostty_main_pid)"
  if [[ -n "$main_pid" ]] && _ghostty_takes_sigusr2 "$main_pid" &&
    kill -SIGUSR2 "$main_pid" 2>/dev/null; then
    RELOADED+=("ghostty")
    _ok "Ghostty" "SIGUSR2 → PID $main_pid"
    return
  fi

  SKIPPED+=("ghostty")
  _skip "Ghostty" "config regenerated but no runtime reload target was found"
}

# Ported from main during the v0.2.520 reconciliation: this branch had no
# kitty reload at all, so a theme change left running kitty windows on the
# old palette until they were restarted.
reload_kitty() {
  # kitty reloads its config (colours included) live on SIGUSR1 — applied to
  # every OS window, no remote-control socket required.
  local pids
  pids="$({
    pgrep -x kitty 2>/dev/null || true
    pgrep -f '^/Applications/kitty\.app/Contents/MacOS/kitty$' 2>/dev/null || true
  } | awk '!seen[$0]++')"
  if [[ -z "$pids" ]]; then
    SKIPPED+=("kitty")
    _skip "Kitty" "not running"
    return
  fi
  local sent=0 pid
  while IFS= read -r pid; do
    [[ -n "$pid" ]] || continue
    kill -SIGUSR1 "$pid" 2>/dev/null && sent=1
  done <<<"$pids"
  if [[ "$sent" == "1" ]]; then
    RELOADED+=("kitty")
    _ok "Kitty" "SIGUSR1 config reload"
  else
    SKIPPED+=("kitty")
    _skip "Kitty" "reload signal not delivered"
  fi
}

_find_tmux_conf() {
  local p
  for p in "$HOME/.config/tmux/tmux.conf" "$HOME/.tmux.conf"; do [[ -f "$p" ]] && {
    printf '%s\n' "$p"; return 0
  }; done
  return 0
}

_refresh_tmux_clients() {
  local client
  while IFS= read -r client; do [[ -n "$client" ]] && tmux refresh-client -t "$client" -S 2>/dev/null || true; done < <(tmux list-clients -F '#{client_name}' 2>/dev/null || true)
}

# reload_tmux: source tmux's config and redraw every client.
reload_tmux() {
  command -v tmux &>/dev/null || {
    SKIPPED+=("tmux")
    _skip "Tmux" "not installed"; return
  }
  tmux list-sessions &>/dev/null || {
    SKIPPED+=("tmux")
    _skip "Tmux" "no active sessions"; return
  }
  local conf out
  conf="$(_find_tmux_conf)"
  [[ -n "$conf" ]] || {
    SKIPPED+=("tmux")
    _skip "Tmux" "config not found"; return
  }
  out="$(tmux source-file "$conf" 2>&1)" || true
  _refresh_tmux_clients
  RELOADED+=("tmux")
  if [[ -n "$out" ]]; then _ok "Tmux" "source-file (warnings: ${out##*: })"; else _ok "Tmux" "source-file $conf"; fi
}
