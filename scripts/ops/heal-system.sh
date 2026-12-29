#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# =============================================================================
# heal-system.sh — System-level repair functions for heal.sh
# Sourced by heal.sh; inherits set -euo pipefail, ui.sh, and shared variables.
# =============================================================================

# The verdicts here and in heal.sh are those of proofs/Dotfiles/Heal.lean.

# _heal_failed WHAT WHY: say so, and count a failed repair (heal.sh's
# REPAIRS_FAILED).
_heal_failed() {
  ui_fail "$1" "$2"
  REPAIRS_FAILED=$((${REPAIRS_FAILED:-0} + 1))
}

# _heal_rm_link LINK: remove a broken symlink; a failure counts as a failed
# repair (heal.sh's REPAIRS_FAILED).
_heal_rm_link() {
  rm -f "$1" 2>/dev/null && return 0
  REPAIRS_FAILED=$((${REPAIRS_FAILED:-0} + 1))
  return 1
}

# _find_broken_links: fill the caller's broken with the dangling symlinks
# near the top of HOME, except those that dangle by design (Chrome's locks).
_find_broken_links() {
  local link
  while IFS= read -r -d '' link; do
    case "$link" in
      *google-chrome-backup* | */SingletonLock | */SingletonCookie | */SingletonSocket) continue ;;
    esac
    if [[ ! -e "$link" ]]; then
      broken+=("$link")
    fi
  done < <(find "$HOME" -maxdepth 3 -type l -print0 2>/dev/null || true)
}

# _confirm_link_removal <link> <target>: ask, unless forced or the link is an
# application's stale lock.
_confirm_link_removal() {
  case "$(basename "$1")" in
    *SingletonLock* | *SingletonCookie*) return 0 ;;
  esac
  ui_confirm "Remove broken symlink $1 -> $2?" n "$FORCE" "$DRY_RUN"
}

# _remove_broken_link LINK TARGET. The log keeps the target: with it the link
# can be made again, say when its disk is back.
_remove_broken_link() {
  if [[ -e "$1" ]]; then
    ui_ok "$1" "works again; kept"
  elif _heal_rm_link "$1"; then
    ui_ok "removed $1"
    FIXES_APPLIED=$((FIXES_APPLIED + 1))
    persist_log "HEAL: removed broken symlink $1 -> $2"
  else
    ui_warn "could not remove $1"
  fi
}

heal_broken_symlinks() {
  local broken=() link target
  _find_broken_links

  if [[ ${#broken[@]} -eq 0 ]]; then
    ui_ok "symlinks"
    return 0
  fi

  ISSUES_FOUND=$((ISSUES_FOUND + ${#broken[@]}))

  for link in "${broken[@]}"; do
    target=$(readlink "$link" 2>/dev/null || echo "unknown")
    if [[ "$DRY_RUN" == "1" ]]; then
      log_dry "remove broken symlink: $link -> $target"
    elif _confirm_link_removal "$link" "$target"; then
      _remove_broken_link "$link" "$target"
    fi
  done
}

# _check_restored_files FILE...: count each as a fix or as a failed repair, by
# whether it is there now.
_check_restored_files() {
  local file restored=0
  for file in "$@"; do
    if [[ -f "$file" || -L "$file" ]]; then
      restored=$((restored + 1))
    else
      _heal_failed "$file" "still missing after chezmoi apply; see 'dot config status'"
    fi
  done
  ((restored > 0)) || return 0
  FIXES_APPLIED=$((FIXES_APPLIED + restored))
  persist_log "HEAL: regenerated $restored critical file(s)"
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
    ui_ok "shell configs"
    return 0
  fi

  if ! command -v chezmoi >/dev/null 2>&1; then
    ui_fail "shell configs" "missing, and chezmoi is not there to write them"
    return 1
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    log_dry "regenerate missing files via chezmoi"
    return 0
  fi
  if [[ "$CHEZMOI_APPLIED" != "1" ]]; then
    _pkg_install "shell configs" 0 1 chezmoi apply --force || return 1
    CHEZMOI_APPLIED=1
  fi
  _check_restored_files "${missing[@]}"
}

heal_missing_xdg_dirs() {
  local xdg_dirs=("$HOME/.config/shell" "$HOME/.config/nvim" "$HOME/.config/git")
  local missing=()

  for dir in "${xdg_dirs[@]}"; do
    [[ -d "$dir" ]] || missing+=("$dir")
  done

  if [[ ${#missing[@]} -eq 0 ]]; then
    ui_ok "xdg directories"
    return 0
  fi

  ISSUES_FOUND=$((ISSUES_FOUND + ${#missing[@]}))
  for dir in "${missing[@]}"; do
    if [[ "$DRY_RUN" == "1" ]]; then
      log_dry "create directory: $dir"
    elif ! mkdir -p "$dir" 2>/dev/null; then
      _heal_failed "$dir" "could not be created: is there a file of that name, or a folder you may not write?"
    else
      ui_ok "$(basename "$dir")"
      FIXES_APPLIED=$((FIXES_APPLIED + 1))
      persist_log "HEAL: created directory $dir"
    fi
  done
}
