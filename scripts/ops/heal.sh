#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# =============================================================================
# Dotfiles Heal Script - Auto-repair common dotfiles issues
# Runs diagnostics and attempts automatic fixes
# Usage: ./scripts/ops/heal.sh [OPTIONS]
# =============================================================================

set -euo pipefail

_cleanup_files=()
LOCK_LINK=""
cleanup() {
  rm -f "${_cleanup_files[@]:-}"
  [[ -z "$LOCK_LINK" ]] || rm -f "$LOCK_LINK"
}
trap cleanup EXIT

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
# shellcheck source=../../lib/dot/log.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/log.sh"
# shellcheck source=../../lib/dot/utils.sh
# shellcheck disable=SC1091
# check_cmd, for scripts/ops/heal-tools.sh which this file sources.
source "$SCRIPT_DIR/../../lib/dot/utils.sh"
# shellcheck source=../../lib/dot/lock.sh
source "$SCRIPT_DIR/../../lib/dot/lock.sh"
DOT_COMMAND="heal"
REPO_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
DOTFILES_SOURCE="$REPO_ROOT"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot/doctor"
HEAL_LOG="$STATE_DIR/heal.log"

# Logging — delegates to shared ui.sh primitives
ui_init
log() { printf '%b\n' "$*"; }
log_info() { ui_info "$@"; }
log_success() { ui_ok "$@"; }
log_warn() { ui_warn "$@"; }
log_error() { ui_err "$@"; }
log_step() {
  echo ""
  ui_section "$*"
}
log_dry() { ui_warn "DRY-RUN" "Would: $*"; }

# Persistent logging
persist_log() {
  mkdir -p "$STATE_DIR"
  echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*" >>"$HEAL_LOG"
  dot_log_pointer "$HEAL_LOG" "dot doctor fix"
}

# Options
DRY_RUN=0
FORCE=0
FIXES_APPLIED=0
ISSUES_FOUND=0
CHEZMOI_APPLIED=0
MISSING_DEPS_FOUND=0

usage() {
  cat <<EOF
Dotfiles Heal - Auto-repair common issues

Usage: $(basename "$0") [OPTIONS]

Options:
  -n, --dry-run   Preview what would be fixed without making changes
  -f, --force     Skip confirmation prompts
  -h, --help      Show this help message

Environment:
  DOTFILES_NONINTERACTIVE=1   Skip all interactive prompts (same as --force)

Repairs:
  - Missing tools (zsh, starship, rg, bat, fzf, zoxide, atuin, yazi, zellij,
    nushell, pueue, wasmtime, sops, age, hyperfine)
  - Broken symlinks in \$HOME (depth 3)
  - Chezmoi drift (re-applies dotfiles)
  - Missing critical files (.zshrc, .bashrc, .profile)
  - Missing XDG config directories

EOF
}

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    -n | --dry-run)
      DRY_RUN=1
      shift
      ;;
    -f | --force)
      FORCE=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      log_error "Unknown option: $1"
      usage
      exit 1
      ;;
  esac
done

# Prevent concurrent execution
# Prefer XDG runtime dir when it exists and is writable; fallback to /tmp.
LOCK_BASE="/tmp"
if [[ -n "${XDG_RUNTIME_DIR:-}" ]] && [[ -d "${XDG_RUNTIME_DIR}" ]] && [[ -w "${XDG_RUNTIME_DIR}" ]]; then
  LOCK_BASE="${XDG_RUNTIME_DIR}"
fi
LOCK_FILE="${LOCK_BASE}/dotfiles-heal.lock"
# _heal_lock: 0 when this run holds the lock: flock, or a link that names this
# process where there is no flock (macOS) or it cannot lock reliably.
_heal_lock() {
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    ! flock -n 9 || return 0
  fi
  dot_lock_link "$LOCK_FILE.pid" || return 1
  LOCK_LINK="$LOCK_FILE.pid" # removed by cleanup() on exit
}
if ! _heal_lock; then
  ui_warn "Already running" "Another instance is active; nothing was repaired"
  exit 75
fi

# =============================================================================
# Load modules (inherit scope: set -euo pipefail, ui.sh, and all variables)
# =============================================================================

# shellcheck source=heal-tools.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/heal-tools.sh"

# shellcheck source=heal-system.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/heal-system.sh"

# shellcheck source=heal-chezmoi.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/heal-chezmoi.sh"

# =============================================================================
# Main
# =============================================================================

# _heal_run REPAIR: run one repair; count it in REPAIRS_FAILED if it fails.
_heal_run() {
  "$1" || REPAIRS_FAILED=$((${REPAIRS_FAILED:-0} + 1))
}

_confirm_heal() {
  if [[ "$DRY_RUN" != "1" ]] && [[ "$FORCE" != "1" ]] && [[ "${DOTFILES_NONINTERACTIVE:-0}" != "1" ]]; then
    log_warn "This will auto-repair your dotfiles environment."
    read -rp "  Continue? [y/N] " response
    if [[ ! "$response" =~ ^[Yy]$ ]]; then
      log_info "Aborted."
      exit 0
    fi
    echo ""
  fi
}

main() {
  echo ""
  printf '  %sDotfiles Heal%s\n' "$BOLD" "$NORMAL"
  echo ""

  if [[ "$DRY_RUN" == "1" ]]; then
    log_info "Dry-run mode (no changes will be made)"
  fi

  _confirm_heal

  # Create backup before making changes
  if [[ "$DRY_RUN" != "1" ]]; then
    _pkg_install "backup" 0 1 create_pre_heal_backup 2>/dev/null || true
  fi

  # Run all repairs; each one that fails is counted, not fatal
  _heal_run heal_missing_dependencies
  _heal_run heal_mise_tools

  # Quick checks (no animation needed)
  _heal_run heal_chezmoi_drift
  _heal_run heal_broken_symlinks
  _heal_run heal_missing_critical_files
  _heal_run heal_missing_xdg_dirs

  # Pre-warm shell caches for fast startup (< 50ms target)
  local prewarm_script="$SCRIPT_DIR/prewarm.sh"
  if [[ -f "$prewarm_script" ]] && [[ "$DRY_RUN" != "1" ]]; then
    log_step "Performance"
    _pkg_install "shell cache pre-warm" 0 1 bash "$prewarm_script" || true
  fi

  _heal_summary
}

# _heal_summary: the closing summary; non-zero when a repair failed, so
# `dot doctor fix` reports it to its caller.
_heal_summary() {
  echo ""
  if [[ "$DRY_RUN" == "1" ]]; then
    if [[ $ISSUES_FOUND -eq 0 ]]; then
      printf '  %sHealthy.%s No issues found.\n' "$BOLD$GREEN" "$NORMAL"
    else
      printf '  Found %d issue(s). Run without --dry-run to apply fixes.\n' "$ISSUES_FOUND"
    fi
  else
    if [[ $ISSUES_FOUND -eq 0 ]]; then
      printf '  %sHealthy.%s No issues found.\n' "$BOLD$GREEN" "$NORMAL"
    elif [[ $FIXES_APPLIED -gt 0 ]]; then
      printf '  %sDone!%s Applied %d fix(es) for %d issue(s).\n' "$BOLD$GREEN" "$NORMAL" "$FIXES_APPLIED" "$ISSUES_FOUND"
      persist_log "HEAL_COMPLETE: $FIXES_APPLIED fixes applied"
      dot_log info "heal_complete" "fixes=$FIXES_APPLIED" "issues=$ISSUES_FOUND"
    else
      printf '  Found %d issue(s) but no fixes could be applied.\n' "$ISSUES_FOUND"
      printf '  Run %sdot doctor%s for diagnostics.\n' "$MAGENTA" "$NORMAL"
    fi
  fi
  echo ""
  if [[ "${REPAIRS_FAILED:-0}" -gt 0 ]]; then
    ui_err "Heal" "$REPAIRS_FAILED repair(s) failed"
    return 1
  fi
}

# Without the lock's descriptor: a program a repair leaves running would keep it.
main 9>&-
