#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# =============================================================================
# Dotfiles Rollback Script - Self-Healing Configuration Recovery
# Safely reverts failed dotfile applications with automatic backup
# Usage: ./scripts/ops/rollback.sh [OPTIONS]
# =============================================================================

set -euo pipefail

_cleanup_files=()
trap 'set +u; rm -f "${_cleanup_files[@]}" 2>/dev/null; set -u' EXIT

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
# shellcheck source=../../lib/dot/log.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/log.sh"
export DOT_COMMAND="rollback"
REPO_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
# Resolve symlinks for consistent path handling
if command -v realpath >/dev/null 2>&1; then
  DOTFILES_SOURCE="$(realpath "${DOTFILES_DIR:-$HOME/.dotfiles}" 2>/dev/null || echo "${DOTFILES_DIR:-$HOME/.dotfiles}")"
elif command -v readlink >/dev/null 2>&1; then
  DOTFILES_SOURCE="$(readlink -f "${DOTFILES_DIR:-$HOME/.dotfiles}" 2>/dev/null || echo "${DOTFILES_DIR:-$HOME/.dotfiles}")"
else
  DOTFILES_SOURCE="${DOTFILES_DIR:-$HOME/.dotfiles}"
fi
BACKUP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/backups"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot/doctor"
ROLLBACK_LOG="$STATE_DIR/rollback.log"
# chezmoi-apply.sh prunes its pre-apply backups to the same count.
MAX_BACKUPS="${DOTFILES_MAX_BACKUPS:-10}"
# sysexits.h EX_TEMPFAIL: the command did nothing because another instance
# holds the lock. Distinct from 1 (the rollback ran and failed) and from 0
# (the rollback ran and succeeded) — a caller has to be able to tell those
# three apart.
EXIT_BUSY=75

# Logging — delegates to shared ui.sh primitives
ui_init
log_info() { ui_info "$@"; }
log_success() { ui_ok "$@"; }
log_warn() { ui_warn "$@"; }
log_error() { ui_err "$@"; }
log_step() {
  echo ""
  ui_section "$*"
}

# Persistent logging
persist_log() {
  mkdir -p "$STATE_DIR"
  echo "[$(date -Iseconds)] $*" >>"$ROLLBACK_LOG"
  dot_log_pointer "$ROLLBACK_LOG" "dot doctor rollback"
}

usage() {
  cat <<EOF
Dotfiles Rollback & Recovery Tool

Usage: $(basename "$0") [COMMAND] [OPTIONS]

Commands:
  status          Show current state and available backups
  backup          Create a manual backup of current dotfiles
  rollback        Rollback to the previous backup
  rollback-to N   Rollback to specific backup number (from status list)
  git-reset       Reset to last tag (stashes changes, keeps old HEAD on rollback-backup/*)
  restore FILE    Restore a specific file from backup
  clean           Remove old backups (keeps last $MAX_BACKUPS)

Options:
  -f, --force     Skip confirmation prompts
  -n, --dry-run   Show what would be done without making changes
  -v, --verbose   Show detailed output
  -h, --help      Show this help message

Examples:
  $(basename "$0") status              # List available backups
  $(basename "$0") backup              # Create manual backup
  $(basename "$0") rollback            # Rollback to previous state
  $(basename "$0") rollback-to 3       # Rollback to backup #3
  $(basename "$0") git-reset           # Reset to last good commit
  $(basename "$0") restore .bashrc     # Restore specific file

EOF
}

# Ensure directories exist
ensure_dirs() {
  mkdir -p "$BACKUP_DIR" "$STATE_DIR"
}

# List available backups
list_backups() {
  local backups=()
  local i=1

  if [[ ! -d "$BACKUP_DIR" ]]; then
    log_warn "No backup directory found"
    return 1 # mutation: ignore unobservable: the only caller runs `list_backups || true`
  fi

  log_step "Available Backups"
  echo ""

  while IFS= read -r backup; do
    if [[ -d "$backup" ]]; then
      local name timestamp size
      name=$(basename "$backup")
      timestamp=$(stat -f "%Sm" -t "%Y-%m-%d %H:%M:%S" "$backup" 2>/dev/null || stat -c "%y" "$backup" 2>/dev/null | cut -d'.' -f1)
      size=$(du -sh "$backup" 2>/dev/null | cut -f1)
      printf "  %2d. %-30s  %s  %s\n" "$i" "$name" "$timestamp" "$size"
      ((i++)) || true
    fi
  done < <(find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" | sort -r)

  if [[ $i -eq 1 ]]; then
    log_warn "No backups found"
    return 1
  fi
  echo ""
}

# Create a backup
create_backup() {
  local reason="${1:-manual}"
  local timestamp
  timestamp=$(date +"%Y%m%d_%H%M%S")
  local backup_name="backup_${timestamp}_${reason}"
  local backup_path="$BACKUP_DIR/$backup_name"

  ensure_dirs
  # Names have one-second resolution. Two backups in the same second (a
  # rollback's own pre_rollback safety copy, say) must not share a directory:
  # the second would overwrite the backup being restored.
  local n=2
  while ! mkdir "$backup_path" 2>/dev/null; do
    backup_name="backup_${timestamp}_${reason}_${n}"
    backup_path="$BACKUP_DIR/$backup_name"
    n=$((n + 1))
  done

  log_step "Creating Backup: $backup_name"

  # List of files/directories to backup
  local targets=(
    "$HOME/.bashrc"
    "$HOME/.zshrc"
    "$HOME/.zshenv"
    "$HOME/.profile"
    "$HOME/.inputrc"
    "$HOME/.vimrc"
    "$HOME/.gitconfig"
    "$HOME/.config/shell"
    "$HOME/.config/nvim"
    "$HOME/.config/git"
    "$HOME/.config/tmux"
    "$HOME/.config/chezmoi"
  )

  local backed_up=0
  for target in "${targets[@]}"; do
    if [[ -e "$target" ]]; then
      local rel_path="${target#"$HOME"/}"
      local dest_dir
      dest_dir=$(dirname "$backup_path/$rel_path")
      mkdir -p "$dest_dir"
      cp -a "$target" "$backup_path/$rel_path" 2>/dev/null || true
      ((backed_up++)) || true
      if [[ "$VERBOSE" == "1" ]]; then log_info "Backed up: $rel_path"; fi
    fi
  done

  local git_commit="unknown"
  if cd "$DOTFILES_SOURCE" 2>/dev/null; then
    git_commit=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")
  fi

  # Record metadata
  cat >"$backup_path/.backup_meta" <<EOF
timestamp=$timestamp
reason=$reason
chezmoi_version=$(chezmoi --version 2>/dev/null || echo "unknown")
git_commit=$git_commit
files_backed_up=$backed_up
EOF

  log_success "Backup created: $backup_path ($backed_up items)"
  persist_log "BACKUP_CREATED: $backup_name ($backed_up items)"

  # Cleanup old backups
  cleanup_old_backups
}

# Cleanup old backups, keeping only MAX_BACKUPS
cleanup_old_backups() {
  local count
  count=$(find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" 2>/dev/null | wc -l | tr -d ' ')

  if [[ $count -gt $MAX_BACKUPS ]]; then
    local to_delete=$((count - MAX_BACKUPS))
    log_info "Cleaning up $to_delete old backup(s)..."

    find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" | sort | head -n "$to_delete" | while read -r old; do
      rm -rf "$old"
      if [[ "$VERBOSE" == "1" ]]; then log_info "Removed: $(basename "$old")"; fi
    done
  fi
}

# Get the most recent backup
get_latest_backup() {
  find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" 2>/dev/null | sort -r | head -1
}

# Get backup by index (1-based)
get_backup_by_index() {
  local index="$1"
  find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" | sort -r | sed -n "${index}p"
}

# Rollback to a specific backup
perform_rollback() {
  local backup_path="$1"
  local dry_run="${2:-0}"

  if [[ ! -d "$backup_path" ]]; then
    log_error "Backup not found: $backup_path"
    return 1
  fi

  log_step "Rollback from: $(basename "$backup_path")"

  # First, create a safety backup of current state
  if [[ "$dry_run" != "1" ]]; then
    create_backup "pre_rollback"
  fi

  # Restore files
  local restored=0
  while IFS= read -r -d '' file; do
    local rel_path="${file#"$backup_path"/}"
    local dest="$HOME/$rel_path"

    # Skip metadata file
    [[ "$rel_path" == ".backup_meta" ]] && continue

    if [[ "$dry_run" == "1" ]]; then
      log_info "[DRY-RUN] Would restore: $rel_path"
    else
      local dest_dir
      dest_dir=$(dirname "$dest")
      mkdir -p "$dest_dir"
      cp -a "$file" "$dest"
      ((restored++)) || true
      if [[ "$VERBOSE" == "1" ]]; then log_info "Restored: $rel_path"; fi
    fi
  done < <(find "$backup_path" -type f -print0)

  if [[ "$dry_run" != "1" ]]; then
    log_success "Rollback complete: $restored file(s) restored"
    persist_log "ROLLBACK: from $(basename "$backup_path"), $restored files restored"
    dot_log info "rollback_end" "files=$restored" "backup=$(basename "$backup_path")"

    # AI-Driven Analysis of the failure
    if command -v dot >/dev/null 2>&1 && [[ "${DOTFILES_AI:-0}" == "1" ]]; then
      log_step "AI Root-Cause Analysis"
      local drift
      drift=$(chezmoi status 2>/dev/null || true)
      local last_log=""
      if cd "$DOTFILES_SOURCE" 2>/dev/null; then
        last_log=$(git log -n 5 --oneline 2>/dev/null || true)
      fi

      local ai_prompt
      ai_prompt="System rollback was triggered from $(basename "$backup_path").
Recent Git History:
$last_log

Current Drift after rollback:
$drift

Analyze why the environment may have reached a state requiring rollback and suggest architectural hardening steps."

      dot ai claude --style hardener "$ai_prompt" || true
    fi
  fi
}

# Git-based rollback
git_reset() {
  local dry_run="${1:-0}"

  if [[ ! -d "$DOTFILES_SOURCE/.git" ]]; then
    log_error "Not a git repository: $DOTFILES_SOURCE"
    return 1
  fi

  log_step "Git Reset Recovery"

  cd "$DOTFILES_SOURCE"

  # Show recent commits
  log_info "Recent commits:"
  git log --oneline -5
  echo ""

  # Uncommitted changes (tracked or untracked) are never discarded: either
  # they are stashed and the stash is confirmed to exist, or we abort.
  if [[ -n "$(git status --porcelain)" ]]; then
    log_warn "Uncommitted changes detected"
    local response="N"
    if [[ "$FORCE" == "1" ]]; then
      response="Y"
    else
      read -t 30 -rp "Stash changes? [y/N] " response || response="N"
    fi
    if [[ ! "$response" =~ ^[Yy]$ ]]; then
      log_error "Aborting: uncommitted changes would be lost. Commit or stash them first."
      return 1
    fi
    local stash_msg
    stash_msg="dot-rollback $(date +%Y%m%d_%H%M%S)"
    if ! git stash push --include-untracked -m "$stash_msg" ||
      ! grep -qF "$stash_msg" < <(git stash list -n 1) ||
      [[ -n "$(git status --porcelain)" ]]; then
      log_error "Aborting: could not stash all changes"
      return 1
    fi
    log_success "Changes stashed as '$stash_msg' (use 'git stash pop' to recover)"
  fi

  # Find last good commit (last tag or HEAD~1)
  local target_commit
  target_commit=$(git describe --tags --abbrev=0 2>/dev/null || echo "HEAD~1")

  log_info "Reset target: $target_commit"

  if [[ "$dry_run" == "1" ]]; then
    log_info "[DRY-RUN] Would reset to: $target_commit"
    git diff --stat HEAD "$target_commit"
  else
    # Create backup first
    create_backup "pre_git_reset"

    # Keep commits made since the target reachable on a named branch.
    local backup_branch
    backup_branch="rollback-backup/$(date +%Y%m%d_%H%M%S)"
    if ! git branch "$backup_branch" HEAD; then
      log_error "Aborting: could not create backup branch $backup_branch"
      return 1
    fi
    log_info "Previous HEAD saved as branch: $backup_branch"

    git reset --hard "$target_commit"
    log_success "Git reset to: $target_commit"

    # Re-apply chezmoi
    if command -v chezmoi >/dev/null 2>&1; then
      log_info "Re-applying chezmoi..."
      chezmoi apply --force --exclude=scripts
      log_success "Chezmoi re-applied"
    fi

    persist_log "GIT_RESET: to $target_commit"
  fi
}

# Restore a specific file from the latest backup
restore_file() {
  local file_path="$1"
  local dry_run="${2:-0}"

  # Normalize path
  file_path="${file_path#"$HOME"/}"
  file_path="${file_path#./}"
  file_path="${file_path#~/}"

  # Validate against path traversal (e.g., "../../etc/passwd")
  # Reject paths containing ".." components
  if [[ "$file_path" == *".."* ]]; then
    log_error "Path traversal detected in file path: $file_path"
    return 1
  fi

  local backup
  backup=$(get_latest_backup)

  if [[ -z "$backup" ]]; then
    log_error "No backups available"
    return 1
  fi

  local source_file="$backup/$file_path"
  if [[ ! -f "$source_file" ]]; then
    log_error "File not found in backup: $file_path"
    log_info "Available files in backup:"
    find "$backup" -type f -name "*.backup_meta" -prune -o -type f -print | sed "s|$backup/||" | head -20
    return 1
  fi

  # Containment is checked on physical paths (pwd -P) on both sides: a
  # logical pwd keeps symlinks, so `$HOME/link -> /elsewhere` would pass,
  # and an unnormalised root (a trailing slash in XDG_DATA_HOME gives
  # `//`) would never match. A path that cannot be resolved stays empty
  # and fails the check: closed, not open.
  local backup_real home_real source_dir dest_dir_real probe
  backup_real="$(cd "$backup" 2>/dev/null && pwd -P)" || backup_real=""
  home_real="$(cd "$HOME" 2>/dev/null && pwd -P)" || home_real=""
  source_dir="$(cd "$(dirname "$source_file")" 2>/dev/null && pwd -P)" || source_dir=""
  if [[ -z "$backup_real" || -z "$source_dir" ||
    ("$source_dir" != "$backup_real" && "$source_dir" != "$backup_real/"*) ]]; then
    log_error "Path traversal detected: resolved path escapes backup directory"
    return 1
  fi

  # The destination directory may have been deleted since the backup:
  # check the nearest existing ancestor.
  probe="$(dirname "$HOME/$file_path")"
  while [[ ! -d "$probe" ]]; do probe="$(dirname "$probe")"; done
  dest_dir_real="$(cd "$probe" 2>/dev/null && pwd -P)" || dest_dir_real=""
  if [[ -z "$home_real" || -z "$dest_dir_real" ||
    ("$dest_dir_real" != "$home_real" && "$dest_dir_real" != "$home_real/"*) ]]; then
    log_error "Path traversal detected: destination escapes HOME directory"
    return 1
  fi

  local dest="$HOME/$file_path"

  if [[ "$dry_run" == "1" ]]; then
    log_info "[DRY-RUN] Would restore: $file_path"
    log_info "From: $source_file"
    log_info "To: $dest"
  else
    # Backup current version
    if [[ -f "$dest" ]]; then
      cp "$dest" "${dest}.rollback.$(date +%Y%m%d_%H%M%S)"
    fi

    local dest_dir
    dest_dir=$(dirname "$dest")
    mkdir -p "$dest_dir"
    cp -a "$source_file" "$dest"
    log_success "Restored: $file_path"
    persist_log "RESTORE_FILE: $file_path"
  fi
}

# Show current status
show_status() {
  log_step "Dotfiles Rollback Status"
  echo ""

  # Chezmoi status
  if command -v chezmoi >/dev/null 2>&1; then
    log_info "Chezmoi version: $(chezmoi --version | head -1)"
    local status
    status=$(chezmoi status 2>/dev/null || echo "")
    if [[ -z "$status" ]]; then
      log_success "Chezmoi: All files in sync"
    else
      log_warn "Chezmoi: $(echo "$status" | wc -l | tr -d ' ') file(s) out of sync"
    fi
  fi

  # Git status
  if [[ -d "$DOTFILES_SOURCE/.git" ]]; then
    cd "$DOTFILES_SOURCE"
    log_info "Git commit: $(git rev-parse --short HEAD)"
    log_info "Git branch: $(git branch --show-current)"
    local changes
    changes=$(git status --porcelain | wc -l | tr -d ' ')
    if [[ "$changes" -eq 0 ]]; then
      log_success "Git: Working tree clean"
    else
      log_warn "Git: $changes uncommitted change(s)"
    fi
  fi

  # List backups
  echo ""
  list_backups || true

  # Recent rollback log
  if [[ -f "$ROLLBACK_LOG" ]]; then
    echo ""
    log_info "Recent rollback activity:"
    tail -5 "$ROLLBACK_LOG" | while read -r line; do
      echo "    $line"
    done
  fi
}

# =============================================================================
# Main
# =============================================================================

FORCE=0
DRY_RUN=0
VERBOSE=0

main() {
  # Options may come anywhere: before the command (`--dry-run restore X`)
  # or after its argument (`rollback-to 3 --force`). Stopping at the first
  # positional used to drop a trailing --force, so the command prompted,
  # read EOF and exited 0 without doing anything.
  local args=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -f | --force) FORCE=1 ;;
      -n | --dry-run) DRY_RUN=1 ;;
      -v | --verbose) VERBOSE=1 ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) args+=("$1") ;;
    esac
    shift
  done
  set -- ${args[@]+"${args[@]}"}
  local command="${1:-status}"
  shift || true
  if [[ "$command" == "help" ]]; then
    usage
    exit 0
  fi

  ensure_dirs

  # Concurrency guard
  LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/dotfiles-rollback.lock"
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    if ! flock -n 9; then
      # Losing the lock means this invocation did nothing. Exiting 0 made
      # "did nothing" indistinguishable from "rolled back" to any caller or
      # CI step, which is the one thing a recovery tool must never be
      # ambiguous about. 75 is EX_TEMPFAIL: nothing is wrong, try again.
      ui_warn "Already running" "Another rollback instance is active"
      exit "$EXIT_BUSY"
    fi
  fi

  dot_log info "rollback_start" "command=$command"

  case "$command" in
    status)
      show_status
      ;;
    backup)
      create_backup "manual"
      ;;
    rollback)
      local latest
      latest=$(get_latest_backup)
      if [[ -z "$latest" ]]; then
        log_error "No backups available for rollback"
        exit 1
      fi
      if [[ "$FORCE" != "1" ]] && [[ "$DRY_RUN" != "1" ]]; then
        read -t 30 -rp "Rollback to $(basename "$latest")? [y/N] " response || response="N"
        [[ ! "$response" =~ ^[Yy]$ ]] && exit 0
      fi
      perform_rollback "$latest" "$DRY_RUN"
      ;;
    rollback-to)
      local index="${1:-}"
      if [[ -z "$index" ]] || ! [[ "$index" =~ ^[0-9]+$ ]]; then
        log_error "Please specify a backup number (see 'status' command)"
        exit 1
      fi
      local backup
      backup=$(get_backup_by_index "$index")
      if [[ -z "$backup" ]]; then
        log_error "Backup #$index not found"
        exit 1
      fi
      if [[ "$FORCE" != "1" ]] && [[ "$DRY_RUN" != "1" ]]; then
        read -t 30 -rp "Rollback to $(basename "$backup")? [y/N] " response || response="N"
        [[ ! "$response" =~ ^[Yy]$ ]] && exit 0
      fi
      perform_rollback "$backup" "$DRY_RUN"
      ;;
    git-reset)
      if [[ "$FORCE" != "1" ]] && [[ "$DRY_RUN" != "1" ]]; then
        read -t 30 -rp "Reset to last known good commit? [y/N] " response || response="N"
        [[ ! "$response" =~ ^[Yy]$ ]] && exit 0
      fi
      git_reset "$DRY_RUN"
      ;;
    restore)
      local file="${1:-}"
      if [[ -z "$file" ]]; then
        log_error "Please specify a file to restore"
        exit 1
      fi
      restore_file "$file" "$DRY_RUN"
      ;;
    clean)
      log_info "Cleaning old backups (keeping last $MAX_BACKUPS)..."
      cleanup_old_backups
      log_success "Cleanup complete"
      ;;
    -h | --help | help)
      usage
      ;;
    *)
      log_error "Unknown command: $command"
      usage
      exit 1
      ;;
  esac
}

main "$@"
