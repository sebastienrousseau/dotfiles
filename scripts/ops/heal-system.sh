#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# =============================================================================
# heal-system.sh — System-level repair functions for heal.sh
# Sourced by heal.sh; inherits set -euo pipefail, ui.sh, and shared variables.
# =============================================================================

# _heal_rm_link LINK: remove a broken symlink; a failure counts as a failed
# repair (heal.sh's REPAIRS_FAILED).
_heal_rm_link() {
  rm -f "$1" 2>/dev/null && return 0
  REPAIRS_FAILED=$((${REPAIRS_FAILED:-0} + 1))
  return 1
}

heal_broken_symlinks() {
  local broken=()

  while IFS= read -r -d '' link; do
    local filename
    filename=$(basename "$link")

    # Skip known false positives (e.g., Chrome lock files in backups)
    [[ "$link" == *"google-chrome-backup"* ]] && continue
    [[ "$filename" == "SingletonLock" || "$filename" == "SingletonCookie" || "$filename" == "SingletonSocket" ]] && continue

    if [[ ! -e "$link" ]]; then
      broken+=("$link")
    fi
  done < <(find "$HOME" -maxdepth 3 -type l -print0 2>/dev/null || true)

  # Special handling for common transient/app locks that dot doctor reported
  local lock_patterns=("SingletonLock" "SingletonCookie")

  if [[ ${#broken[@]} -eq 0 ]]; then
    printf '  \033[38;5;42m✓\033[0m symlinks\n'
    return 0
  fi

  ISSUES_FOUND=$((ISSUES_FOUND + ${#broken[@]}))

  for link in "${broken[@]}"; do
    local target
    target=$(readlink "$link" 2>/dev/null || echo "unknown")
    local filename
    filename=$(basename "$link")

    local is_lock=0
    for pat in "${lock_patterns[@]}"; do
      if [[ "$filename" == *"$pat"* ]]; then
        is_lock=1
        break
      fi
    done

    if [[ "$DRY_RUN" == "1" ]]; then
      log_dry "remove broken symlink: $link -> $target"
    else
      if [[ "$is_lock" == "0" ]] && [[ "$FORCE" != "1" ]] && [[ "${DOTFILES_NONINTERACTIVE:-0}" != "1" ]]; then
        read -rp "Remove broken symlink $link -> $target? [y/N] " response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
          continue
        fi
      fi
      if _heal_rm_link "$link"; then
        printf '  \033[38;5;42m✓\033[0m removed %s\n' "$link"
        FIXES_APPLIED=$((FIXES_APPLIED + 1))
        persist_log "HEAL: removed broken symlink $link"
      else
        printf '  \033[38;5;214m⚠\033[0m could not remove %s\n' "$link"
      fi
    fi
  done
}

_count_restored_files() {
  local restored=0 file
  for file in "$@"; do
    [[ -f "$file" || -L "$file" ]] && restored=$((restored + 1))
  done
  printf '%d\n' "$restored"
}

heal_missing_critical_files() {
  local critical_files=("$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile")
  local missing=() file

  for file in "${critical_files[@]}"; do
    if [[ ! -f "$file" ]] && [[ ! -L "$file" ]]; then
      missing+=("$file")
      ISSUES_FOUND=$((ISSUES_FOUND + 1))
    fi
  done

  if [[ ${#missing[@]} -eq 0 ]]; then
    printf '  \033[38;5;42m✓\033[0m shell configs\n'
    return 0
  fi

  command -v chezmoi >/dev/null 2>&1 || return 1

  if [[ "$DRY_RUN" == "1" ]]; then
    log_dry "regenerate missing files via chezmoi"
    return 0
  fi
  [[ "$CHEZMOI_APPLIED" != "1" ]] || return 0
  _pkg_install "shell configs" 0 1 chezmoi apply --force || return 1
  CHEZMOI_APPLIED=1
  local restored
  restored="$(_count_restored_files "${missing[@]}")"
  FIXES_APPLIED=$((FIXES_APPLIED + restored))
  persist_log "HEAL: regenerated $restored critical file(s)"
}

heal_missing_xdg_dirs() {
  local xdg_dirs=("$HOME/.config/shell" "$HOME/.config/nvim" "$HOME/.config/git")
  local missing=()

  for dir in "${xdg_dirs[@]}"; do
    [[ -d "$dir" ]] || missing+=("$dir")
  done

  if [[ ${#missing[@]} -eq 0 ]]; then
    printf '  \033[38;5;42m✓\033[0m xdg directories\n'
    return 0
  fi

  ISSUES_FOUND=$((ISSUES_FOUND + ${#missing[@]}))
  for dir in "${missing[@]}"; do
    if [[ "$DRY_RUN" == "1" ]]; then
      log_dry "create directory: $dir"
    else
      mkdir -p "$dir"
      printf '  \033[38;5;42m✓\033[0m %s\n' "$(basename "$dir")"
      FIXES_APPLIED=$((FIXES_APPLIED + 1))
      persist_log "HEAL: created directory $dir"
    fi
  done
}
