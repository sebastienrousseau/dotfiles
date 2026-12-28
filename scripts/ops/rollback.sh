#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# dot doctor rollback: put back the files an apply changed
# The generations it restores are recorded and replayed by
# lib/dot/generations.sh; this script chooses one, asks and reports.
# Usage: ./scripts/ops/rollback.sh [COMMAND] [OPTIONS]
# =============================================================================

set -euo pipefail

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
# shellcheck source=../../lib/dot/log.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/log.sh"
# shellcheck source=../../lib/dot/generations.sh
source "$SCRIPT_DIR/../../lib/dot/generations.sh"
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
BACKUP_DIR="$(dot_gen_root)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot/doctor"
ROLLBACK_LOG="$STATE_DIR/rollback.log"
MAX_BACKUPS="${DOTFILES_MAX_BACKUPS:-10}"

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

_limits() {
  cat <<'EOF'
Not undone: installed packages and tools, what run_ scripts and hooks changed,
and the dotfiles source, so the next apply brings the same change back.
Not saved: chezmoi apply with --exclude=scripts or with a target, and theme
switches, which undo themselves.
EOF
}

usage() {
  cat <<EOF
dot doctor rollback: put back the files an apply changed

Usage: dot doctor rollback [COMMAND] [OPTIONS]

Commands:
  rollback        Go back to before the last apply (the default). Run again,
                  it goes one apply further back
  rollback-to N   Go back to backup N of the status list
  status          Show the current state and the backups
  backup          Back up the main shell, editor and git files now
  restore FILE    Put back one file from the newest backup that has it
  git-reset       Reset the source to its last tag and apply it (stashes
                  changes, keeps the old HEAD on rollback-backup/*)
  state-layout    Undo the move of dot's state to a directory per domain,
                  right before a downgrade
  clean           Remove old backups (keeps the last $MAX_BACKUPS)

Options:
  -f, --force     Do not ask first
  -n, --dry-run   Show what would be done and change nothing
  -v, --verbose   Show detailed output
  -h, --help      Show this help message

Every full apply saves the files it is about to change, whichever command
starts it: dot config apply and update, dot system update, dot doctor fix, the
installer or chezmoi apply. A rollback restores their content, permissions and
symlinks, removes the files the apply created, and checks each one. If it is
interrupted, run it again: it finishes.

$(_limits)
A backup from an older release has no list of the files its apply created:
those stay.

EOF
}

# List available backups
list_backups() {
  local name i=0 note
  log_step "Available Backups"
  echo ""
  while IFS= read -r name; do
    i=$((i + 1))
    note=""
    [[ ! -e "$BACKUP_DIR/$name/.undone" ]] || note="  (rolled back)"
    printf "  %2d. %-38s  %s%s\n" "$i" "$name" "$(du -sh "$BACKUP_DIR/$name" 2>/dev/null | cut -f1)" "$note"
  done < <(dot_gen_list)
  if [[ $i -eq 0 ]]; then
    log_warn "No backups found"
    return 0
  fi
  echo ""
}

# create_backup REASON: save the main shell, editor and git files as a
# generation. What an apply changes is saved by the apply itself.
create_backup() {
  local reason="$1" rel name lines=""
  if [[ ! "$reason" =~ ^[a-z_]+$ ]]; then
    log_error "Invalid backup reason: $reason"
    return 1
  fi
  for rel in .bashrc .zshrc .zshenv .profile .inputrc .vimrc .gitconfig \
    .config/shell .config/nvim .config/git .config/tmux .config/chezmoi; do
    [[ -e "$HOME/$rel" || -L "$HOME/$rel" ]] || continue
    lines+="tree"$'\t'"$rel"$'\n'
    if [[ "$VERBOSE" == "1" ]]; then log_info "Backing up: $rel"; fi
  done
  dot_gen_lock || return $?
  log_step "Creating Backup"
  name="$(dot_gen_record "$reason" <<<"$lines")" || return 1
  log_success "Backup created: $BACKUP_DIR/$name ($(dot_gen_meta "$name" files_backed_up) items)"
  persist_log "BACKUP_CREATED: $name"
  cleanup_old_backups
}

# Cleanup old backups, keeping only MAX_BACKUPS
cleanup_old_backups() {
  local removed
  removed="$(dot_gen_prune)"
  [[ -n "$removed" ]] || return 0
  log_info "Cleaned up $(wc -l <<<"$removed" | tr -d ' ') old backup(s)"
  if [[ "$VERBOSE" == "1" ]]; then log_info "Removed: $removed"; fi
}

# confirm QUESTION: 0 for y or Y, or with --force. No answer (30 s, or no
# terminal) is not a "no" the caller chose: it exits 1 so a script can tell.
confirm() {
  local response
  [[ "$FORCE" != "1" ]] || return 0
  if ! read -t 30 -rp "$1 [y/N] " response; then
    echo ""
    log_error "No answer: nothing changed. Use --force to go ahead without asking."
    exit 1
  fi
  [[ "$response" =~ ^[Yy]$ ]]
}

# lock_all: no dot command may apply or record while files are put back.
lock_all() {
  local domain
  for domain in config system; do
    dot_lock "$domain" || return $?
  done
  dot_gen_lock
}

# show_changes NAME: what a rollback to NAME does, one line per path.
show_changes() {
  local changes action rel prefix=""
  changes="$(dot_gen_diff "$1")" || return 1
  [[ "$DRY_RUN" != "1" ]] || prefix="[DRY-RUN] "
  if [[ -z "$changes" ]]; then
    log_info "${prefix}Nothing to change: the files are as $1 has them"
    return 0
  fi
  while IFS=$'\t' read -r action rel; do
    log_info "${prefix}Would $action: $rel"
  done <<<"$changes"
}

# _rollback_ai_analysis NAME: with DOTFILES_AI=1, ask why this was needed.
_rollback_ai_analysis() {
  command -v dot >/dev/null 2>&1 && [[ "${DOTFILES_AI:-0}" == "1" ]] || return 0
  log_step "AI Root-Cause Analysis"
  dot ai claude --style hardener "System rollback was triggered from $1.
Recent Git History:
$(git -C "$DOTFILES_SOURCE" log -n 5 --oneline 2>/dev/null || true)

Current Drift after rollback:
$(chezmoi status 2>/dev/null || true)

Analyze why the environment may have reached a state requiring rollback and suggest architectural hardening steps." || true
}

# _rollback_report NAME CHANGED: what was done, how to undo it, what stays.
_rollback_report() {
  local dir
  log_success "Rollback complete: $2 file(s) restored or removed, all verified"
  for dir in ${DOT_GEN_KEPT[@]+"${DOT_GEN_KEPT[@]}"}; do
    log_warn "Kept $dir: it holds files the apply did not create"
  done
  log_info "To undo this: dot doctor rollback rollback-to $(dot_gen_list | grep -nFx -- "$DOT_GEN_SAFETY" | cut -d: -f1)"
  if [[ -z "$(dot_gen_meta "$1" manifest_sha256)" ]]; then
    log_warn "$1 has no manifest: files the apply created are not known, and stay"
  fi
  _limits
}

# perform_rollback NAME
perform_rollback() {
  local changed
  log_step "Rollback from: $1"
  if [[ "$DRY_RUN" == "1" ]]; then
    show_changes "$1"
    return
  fi
  lock_all || return $?
  if [[ "$VERBOSE" == "1" ]]; then show_changes "$1" || return 1; fi
  changed="$(dot_gen_diff "$1" | wc -l | tr -d ' ')" || return 1
  log_info "If this is interrupted, finish it with: bash $SCRIPT_DIR/rollback.sh"
  if ! dot_gen_rollback "$1"; then
    persist_log "ROLLBACK_FAILED: from $1"
    if [[ -n "$(dot_gen_pending)" ]]; then
      log_error "Rollback not finished. Solve what is named above and run it again."
    else
      log_error "Nothing changed."
    fi
    return 1
  fi
  _rollback_report "$1" "$changed"
  cleanup_old_backups
  persist_log "ROLLBACK: from $1, $changed files restored"
  dot_log info "rollback_end" "files=$changed" "backup=$1"
  _rollback_ai_analysis "$1"
}

# confirm_rollback NAME: show the changes, ask, roll back.
confirm_rollback() {
  if [[ "$FORCE" != "1" && "$DRY_RUN" != "1" ]]; then
    show_changes "$1" || return 1
    confirm "Rollback to $1?" || return 0
  fi
  perform_rollback "$1"
}

# cmd_rollback: an interrupted rollback first, else the last apply.
cmd_rollback() {
  local name
  name="$(dot_gen_pending)"
  if [[ -n "$name" ]]; then
    log_warn "A rollback to $name was interrupted: finishing it"
  else
    name="$(dot_gen_default)"
  fi
  if [[ -z "$name" ]]; then
    log_error "No backups available for rollback"
    return 1
  fi
  confirm_rollback "$name"
}

# cmd_rollback_to N
cmd_rollback_to() {
  local name
  if ! [[ "${1:-}" =~ ^[0-9]+$ ]]; then
    log_error "Please specify a backup number (see 'status' command)"
    return 1
  fi
  name="$(dot_gen_list | awk -v n="$1" 'NR == n + 0')"
  if [[ -z "$name" ]]; then
    log_error "Backup #$1 not found"
    return 1
  fi
  confirm_rollback "$name"
}

_git_reset_stash_dirty() {
  [[ -n "$(git status --porcelain)" ]] || return 0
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
}

# _git_reset_apply: apply the source as it is now, saved first like any apply.
_git_reset_apply() {
  local saved
  command -v chezmoi >/dev/null 2>&1 || return 0
  log_info "Re-applying chezmoi..."
  if ! saved="$(dot_gen_record_apply pre_git_reset)"; then
    log_error "The source is reset, but not applied: what it changes could not be saved"
    return 1
  fi
  DOT_GENERATION="${saved:-none}" chezmoi apply --force --exclude=scripts
  cleanup_old_backups
  log_success "Chezmoi re-applied"
}

# Git-based rollback
git_reset() {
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

  # Find last good commit (last tag or HEAD~1)
  local target_commit
  target_commit=$(git describe --tags --abbrev=0 2>/dev/null || echo "HEAD~1")

  log_info "Reset target: $target_commit"

  if [[ "$DRY_RUN" == "1" ]]; then
    log_info "[DRY-RUN] Would reset to: $target_commit"
    git diff --stat HEAD "$target_commit"
    return 0
  fi

  lock_all || return $?
  _git_reset_stash_dirty || return 1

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
  persist_log "GIT_RESET: to $target_commit"
  _git_reset_apply
}

# _find_in_backups REL: the newest backup that has the file REL.
_find_in_backups() {
  local name
  while IFS= read -r name; do
    [[ -f "$BACKUP_DIR/$name/$1" ]] || continue
    printf '%s\n' "$name"
    return 0
  done < <(dot_gen_list)
}

# _inside DIR ROOT: DIR is ROOT or below it. Both are compared as physical
# paths (pwd -P): a logical one keeps symlinks, so `$HOME/link -> /elsewhere`
# would pass, and an unnormalised root (a trailing slash in XDG_DATA_HOME
# gives `//`) would never match. A path that cannot be resolved is outside.
_inside() {
  local dir root
  dir="$(cd "$1" 2>/dev/null && pwd -P)" || return 1
  root="$(cd "$2" 2>/dev/null && pwd -P)" || return 1
  [[ "$dir" == "$root" || "$dir" == "$root"/* ]]
}

# _restore_guard NAME REL: refuse a path that leaves the backup or HOME.
_restore_guard() {
  local probe
  if ! _inside "$(dirname "$BACKUP_DIR/$1/$2")" "$BACKUP_DIR/$1"; then
    log_error "Path traversal detected: resolved path escapes backup directory"
    return 1
  fi
  # The destination directory may have been deleted since the backup:
  # check the nearest existing ancestor.
  probe="$(dirname "$HOME/$2")"
  while [[ ! -d "$probe" ]]; do probe="$(dirname "$probe")"; done
  if ! _inside "$probe" "$HOME"; then
    log_error "Path traversal detected: destination escapes HOME directory"
    return 1
  fi
}

# _restore_not_found REL: say what the newest backup has instead.
_restore_not_found() {
  local latest
  latest="$(dot_gen_list | head -n 1)"
  if [[ -z "$latest" ]]; then
    log_error "No backups available"
    return 1
  fi
  log_error "File not found in backup: $1"
  log_info "Available files in the newest backup:"
  (cd "$BACKUP_DIR/$latest" && find . -type f ! -name '.backup_*' ! -name .undone) | sed 's|^\./||' | head -20
  return 1
}

# restore_file FILE: put back one file from the newest backup that has it.
restore_file() {
  local rel="$1" name dest
  rel="${rel#"$HOME"/}"
  rel="${rel#./}"
  rel="${rel#\~/}"
  # Validate against path traversal (e.g., "../../etc/passwd")
  if [[ "$rel" == *".."* ]]; then
    log_error "Path traversal detected in file path: $rel"
    return 1
  fi
  name="$(_find_in_backups "$rel")"
  if [[ -z "$name" ]]; then
    _restore_not_found "$rel"
    return 1
  fi
  _restore_guard "$name" "$rel" || return 1

  dest="$HOME/$rel"
  if [[ "$DRY_RUN" == "1" ]]; then
    log_info "[DRY-RUN] Would restore: $rel"
    log_info "From: $BACKUP_DIR/$name/$rel"
    log_info "To: $dest"
    return 0
  fi
  lock_all || return $?
  if [[ -f "$dest" ]]; then
    cp -p "$dest" "${dest}.rollback.$(date +%Y%m%d_%H%M%S)"
  fi
  dot_gen_restore_file "$name" "$rel" || return 1
  log_success "Restored: $rel (from $name)"
  persist_log "RESTORE_FILE: $rel from $name"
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

  if [[ -n "$(dot_gen_pending)" ]]; then
    log_warn "A rollback to $(dot_gen_pending) was interrupted; finish it: dot doctor rollback"
  fi

  # List backups
  echo ""
  list_backups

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
ARGS=()

# parse_args ARG...: options may come anywhere, before the command
# (`--dry-run restore X`) or after its argument (`rollback-to 3 --force`).
# Sets FORCE, DRY_RUN, VERBOSE and ARGS, the words that are left.
parse_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      -f | --force) FORCE=1 ;;
      -n | --dry-run) DRY_RUN=1 ;;
      -v | --verbose) VERBOSE=1 ;;
      -h | --help | help)
        usage
        exit 0
        ;;
      *) ARGS+=("$arg") ;;
    esac
  done
}

cmd_git_reset() {
  [[ "$DRY_RUN" == "1" ]] || confirm "Reset to last known good commit?" || return 0
  git_reset
}

cmd_restore() {
  if [[ -z "${1:-}" ]]; then
    log_error "Please specify a file to restore"
    return 1
  fi
  restore_file "$1"
}

cmd_clean() {
  log_info "Cleaning old backups (keeping last $MAX_BACKUPS)..."
  dot_gen_lock || return $?
  cleanup_old_backups
  log_success "Cleanup complete"
}

# cmd_state_layout: before a downgrade, put dot's state back where releases
# without a directory per domain look for it.
cmd_state_layout() {
  local -a args=()
  [[ "$DRY_RUN" != "1" ]] || args=(--dry-run)
  bash "$REPO_ROOT/install/migrate/rollback-state-to-domains.sh" ${args[@]+"${args[@]}"} || return $?
  log_info "Downgrade before the next apply: an apply of this version moves the state again."
}

main() {
  parse_args "$@"
  set -- ${ARGS[@]+"${ARGS[@]}"}
  local command="${1:-rollback}"
  shift || true
  dot_log info "rollback_start" "command=$command"

  case "$command" in
    status) show_status ;;
    backup) create_backup "${1:-manual}" ;;
    rollback) cmd_rollback ;;
    rollback-to) cmd_rollback_to "$@" ;;
    git-reset) cmd_git_reset ;;
    restore) cmd_restore "$@" ;;
    state-layout) cmd_state_layout ;;
    clean) cmd_clean ;;
    *)
      log_error "Unknown command: $command"
      usage
      exit 1
      ;;
  esac
}

main "$@"
