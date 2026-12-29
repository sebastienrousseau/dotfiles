#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot doctor restore - Restore dotfiles from backup or previous state
# Usage: dot doctor restore [--list|-l|--latest|-L|<backup-id>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck source=../../../lib/dot/generations.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/generations.sh"
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"

# Only the checkout chezmoi applies: --git replaces its files.
SOURCE="$(dot_chezmoi_tree)" || SOURCE=""
BACKUP_DIR="$(dot_gen_root)"

ui_init

usage() {
  echo "Usage: dot doctor restore [OPTIONS]"
  echo ""
  echo "Options:"
  echo "  --list, -l       List available backups"
  echo "  --latest, -L     Undo the last apply (dot doctor rollback --force)"
  echo "  --git, -g <ref>  Restore from git ref (commit, tag, branch)"
  echo "  --diff, -d <ref> Show diff between current and ref"
  echo "  --dry-run, -n    Show what would be restored"
  echo "  -h, --help       Show this help"
  echo ""
  echo "Examples:"
  echo "  dot doctor restore --list"
  echo "  dot doctor restore --latest"
  echo "  dot doctor restore --git HEAD~1"
  echo "  dot doctor restore --git v0.2.470"
}

list_backups() {
  if [[ ! -d "$BACKUP_DIR" ]]; then
    log_warn "No backups found at $BACKUP_DIR"
    return 1
  fi

  ui_header "Available Backups"
  echo "─────────────────────────────────────────"

  while IFS= read -r backup; do
    echo "  $backup"
  done < <(dot_gen_list)

  echo ""
  echo ""
  ui_header "Git History (last 10)"
  echo "─────────────────────────────────────────"

  if [[ -n "$SOURCE" && -e "$SOURCE/.git" ]]; then
    git_history "$SOURCE"
  else
    echo "  $(dot_source_without_git "$SOURCE")"
  fi
}

# A fresh `git init` has no history: git log exits 128 there.
git_history() {
  if git -C "$1" rev-parse -q --verify HEAD >/dev/null; then
    git -C "$1" log --oneline -10
  else
    echo "  (no commits yet)"
  fi
}

# Set GIT_COMMIT to the commit of SOURCE that REF names, or
# log why not and return 1. A ref starting with '-' would reach git as an
# option (--output=FILE writes anywhere), so it is refused, and
# --end-of-options keeps rev-parse from reading it as one either. Only the
# resolved commit id is ever passed on to git.
resolve_git_target() {
  local ref="$1"
  if [[ -z "$SOURCE" || ! -e "$SOURCE/.git" ]]; then
    log_error "$(dot_source_without_git "$SOURCE")"
    return 1
  fi
  if [[ -z "$ref" || "$ref" == -* ]]; then
    log_error "Invalid git ref: '$ref'"
    return 1
  fi
  GIT_COMMIT="$(git -C "$SOURCE" rev-parse --verify --quiet --end-of-options "${ref}^{commit}")" || {
    log_error "Unknown git ref: $ref"
    return 1
  }
}

# keep_local_changes REF: what is not committed goes into a stash of its own
# before the files of GIT_COMMIT replace it, and stays in place until then. An
# untracked file that they would replace is in no stash, so it stops the
# restore. Returns 1 when the changes cannot be kept.
keep_local_changes() {
  local saved lost
  lost="$(comm -12 <(git -C "$SOURCE" ls-files --others | LC_ALL=C sort) \
    <(git -C "$SOURCE" ls-tree -r --name-only "$GIT_COMMIT" | LC_ALL=C sort) | head -n 1)"
  if [[ -n "$lost" ]]; then
    log_error "Nothing was restored: $lost is not in git here, and $1 has a file of that name. Move it away first."
    return 1
  fi
  if ! saved="$(git -C "$SOURCE" stash create "dot doctor restore --git $1")" ||
    ! { [[ -z "$saved" ]] || git -C "$SOURCE" stash store -m "dot doctor restore --git $1" "$saved"; }; then
    log_error "Nothing was restored: your uncommitted changes could not be saved. Commit them first."
    return 1
  fi
  [[ -z "$saved" ]] || log_info "Your uncommitted changes are saved; to get them back: git -C $SOURCE stash apply ${saved:0:12}"
}

restore_from_git() {
  local ref="$1"
  local dry_run="${2:-false}"

  resolve_git_target "$ref" || return 1

  log_info "Restoring from git ref: $ref"

  if $dry_run; then
    log_info "Dry run - showing changes:"
    git -C "$SOURCE" diff "$GIT_COMMIT" --stat --
    return 0
  fi

  # Restore
  dot_gen_lock || return $?
  keep_local_changes "$ref" || return 1
  git -C "$SOURCE" checkout "$GIT_COMMIT" -- .
  log_success "Restored from $ref"

  # Re-apply chezmoi
  if has_command chezmoi; then
    apply_restored
  fi
}

# apply_restored: apply the source, the files it changes saved first. Saved
# here, since the source of an older ref may not do it itself.
apply_restored() {
  local saved
  if ! saved="$(dot_gen_record_apply pre_restore)"; then
    log_error "The source is restored, but not applied: what it changes could not be saved"
    return 1
  fi
  [[ -z "$saved" ]] || log_info "Backup created: $saved (undo: dot doctor rollback)"
  log_info "Re-applying chezmoi..."
  DOT_GENERATION="${saved:-none}" chezmoi apply
  dot_gen_prune >/dev/null
}

show_diff() {
  resolve_git_target "$1" || return 1
  git -C "$SOURCE" diff "$GIT_COMMIT" --
}

# restore_latest: the one way back is dot doctor rollback.
restore_latest() {
  local latest
  local -a args=(--force)
  latest="$(dot_gen_pending)"
  [[ -n "$latest" ]] || latest="$(dot_gen_default)"
  if [[ -z "$latest" ]]; then
    log_error "No backups found"
    return 1
  fi
  log_info "Restoring from: $latest"
  ! $DRY_RUN || args=(--dry-run)
  exec bash "$SCRIPT_DIR/../../../scripts/ops/rollback.sh" "${args[@]}" rollback
}

# Parse every flag before acting, so `--git REF --dry-run` is a dry run.
DRY_RUN=false
ACTION=""
REF=""

need_ref() {
  if [[ $# -lt 2 ]]; then
    log_error "$1 needs a git ref"
    usage
    exit 1
  fi
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -l | --list) ACTION=list ;;
      --latest | -L) ACTION=latest ;;
      --git | -g | --diff | -d)
        need_ref "$@"
        ACTION="$1"
        REF="$2"
        shift
        ;;
      --dry-run | -n) DRY_RUN=true ;;
      -h | --help) ACTION=help ;;
      *)
        usage >&2
        dot_usage_error "unknown option '$1'"
        ;;
    esac
    shift
  done
}

# No action: show usage.
run_action() {
  case "$ACTION" in
    list) list_backups ;;
    latest) restore_latest ;;
    --git | -g) restore_from_git "$REF" "$DRY_RUN" ;;
    --diff | -d) show_diff "$REF" ;;
    *) usage ;;
  esac
}

parse_args "$@"
run_action
