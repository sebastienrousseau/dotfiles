#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by dot_zshrc.tmpl / dot_bashrc; inherits set -euo pipefail from the caller.

# 05-safety.sh: Core Safety Settings
# Part of the "Core Layer"

# Set sane defaults for safety, though be careful with -e in interactive shell
# Use 'set -o pipefail' to catch pipeline errors if supported
if [[ -n "$BASH_VERSION" ]] || [[ -n "$ZSH_VERSION" ]]; then
  set -o pipefail 2>/dev/null || true
fi

# Prevent file overwrite with redirection (force use of >|)
set -o noclobber

# Strict destructive-operation confirmation helper.
# Enabled when DOTFILES_ALIAS_STRICT_MODE=1.
dot_confirm_destructive() {
  local action="${1:-destructive operation}"
  local log_file="${DOTFILES_DESTRUCTIVE_LOG:-$HOME/.dotfiles_destruction.log}"
  local ts

  if [[ "${DOTFILES_ALIAS_STRICT_MODE:-0}" != "1" ]]; then
    return 0
  fi

  if [[ ! -t 0 ]]; then
    if [[ "${DOTFILES_FORCE_DESTRUCTIVE:-0}" == "1" ]]; then
      ts="$(date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date)"
      printf "%s\tuser=%s\thost=%s\tpwd=%s\taction=%s\tmode=forced\n" \
        "$ts" "${USER:-unknown}" "${HOSTNAME:-unknown}" "${PWD:-unknown}" "$action" >>"$log_file" 2>/dev/null || true
      return 0
    fi
    echo "[STRICT] Refusing ${action} without TTY confirmation." >&2
    return 1
  fi

  echo "[STRICT] About to run: ${action}" >&2
  # Not `read -p`: in zsh that reads from a coprocess, so no YES was one.
  local confirm=""
  printf 'Type YES to continue: ' >&2
  read -r confirm
  if [[ "$confirm" == "YES" ]]; then
    ts="$(date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date)"
    printf "%s\tuser=%s\thost=%s\tpwd=%s\taction=%s\tmode=confirmed\n" \
      "$ts" "${USER:-unknown}" "${HOSTNAME:-unknown}" "${PWD:-unknown}" "$action" >>"$log_file" 2>/dev/null || true
    return 0
  fi
  return 1
}

# Whoever signed in to Antigravity with `dot ai login` has the sign-in in this
# file, where the sandbox can read it. Without this, the next agy that runs
# outside the sandbox moves it into the keyring, and the agent is signed out.
if [[ -f "$HOME/.gemini/antigravity-cli/antigravity-oauth-token-unified" ]]; then
  export AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1
fi
