# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau

# _rd_is_protected <resolved path>: a directory that must never go. Both the
# literal path and the resolved (symlink-followed) one are compared, for macOS
# /etc -> /private/etc, /var -> /private/var, etc.
_rd_is_protected() {
  local dangerous resolved_dangerous
  for dangerous in "/" "$HOME" /etc /usr /var /opt /bin /sbin /lib /tmp /root; do
    resolved_dangerous="$dangerous"
    if [[ -d "$dangerous" ]]; then
      resolved_dangerous="$(cd "$dangerous" 2>/dev/null && pwd -P)" || true
    fi
    case "$1" in
      "$dangerous" | "$dangerous/" | "$resolved_dangerous" | "$resolved_dangerous/") return 0 ;;
    esac
  done
  return 1
}

# _rd_confirm_home <resolved path>: ask before a directory directly under home.
_rd_confirm_home() {
  local confirm=""
  if [[ "$1" != "$HOME/"* || "$1" == "$HOME/"*/* ]]; then
    return 0
  fi
  echo "[WARNING] About to delete top-level home directory: $1"
  # Not `read -p`: that reads from a coprocess in zsh.
  if [[ -t 0 ]]; then printf 'Are you sure? [y/N] ' >&2; fi
  read -r confirm
  [[ "$confirm" != [yY]* ]] || return 0
  echo "Aborted."
  return 1
}

# rd: Function to remove a directory and its files
rd() {
  if [[ "$#" != 1 ]]; then
    echo "[ERROR] Please add one argument" >&2
    return 1
  fi

  local target="$1" resolved
  if [[ ! -d "$target" ]]; then
    echo "[ERROR] Directory does not exist: $target" >&2
    return 1
  fi
  resolved="$(cd "$target" 2>/dev/null && pwd -P)" || {
    echo "[ERROR] Cannot resolve path: $target" >&2
    return 1
  }
  if _rd_is_protected "$resolved"; then
    echo "[ERROR] Refusing to delete protected path: $resolved" >&2
    return 1
  fi
  _rd_confirm_home "$resolved" || return 1

  rm -rf "$target" || {
    echo "[ERROR] Failed to delete: $target" >&2
    return 1
  }
  echo "[INFO] Successfully deleted: $target"
  ls -lh 2>/dev/null || true
}
