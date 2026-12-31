#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot doctor restore - Restore dotfiles from backup or previous state
# Usage: dot doctor restore [--list|-l|--latest|-L|<backup-id>]

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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
    git -C "$1" --no-pager log --oneline -10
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

# hidden_edits: the changed files that git was told not to look at
# (assume-unchanged, skip-worktree), one a line. It asks an index without
# those marks, a copy.
hidden_edits() {
  local marked index rc=0
  marked="$(git -C "$SOURCE" ls-files -v | grep -c '^[a-zS] ' || true)"
  [[ "$marked" != 0 ]] || return 0
  index="$(mktemp "${TMPDIR:-/tmp}/dot-restore.XXXXXX")" || return 1
  cp "$(git -C "$SOURCE" rev-parse --absolute-git-dir)/index" "$index" &&
    git -C "$SOURCE" ls-files -z | GIT_INDEX_FILE="$index" git -C "$SOURCE" update-index -z --no-skip-worktree --stdin &&
    git -C "$SOURCE" ls-files -z | GIT_INDEX_FILE="$index" git -C "$SOURCE" update-index -z --no-assume-unchanged --stdin &&
    { git -C "$SOURCE" diff --name-only -z --diff-filter=d && GIT_INDEX_FILE="$index" git -C "$SOURCE" diff --name-only -z --diff-filter=d; } |
    tr '\0' '\n' | LC_ALL=C sort | uniq -u || rc=1
  rm -f "${index:?}"
  return "$rc"
}

# first_clash [any-case]: of lines "t<path>", files of a commit, and "m<path>",
# files that are only here, the first of the second that the first may take the
# place of: one at the same path, above it or below it. With any-case, on a
# disk where A and a are one name, names are compared in small letters, and one
# with more than plain ASCII in it could be any name.
first_clash() {
  LC_ALL=C awk -v any="${1:-}" '
    function up(p) { return match(p, /\/[^\/]*$/) ? substr(p, 1, RSTART - 1) : "" }
    function key(p) {
      if (any == "") return p
      if (match(p, /[^ -~]/)) p = up(substr(p, 1, RSTART))
      return tolower(p)
    }
    { kind = substr($0, 1, 1); path = substr($0, 2); sub(/\/$/, "", path); k = key(path) }
    kind == "t" && path != "" { file[k]; for (p = k; p != "" && !(up(p) in folder); p = up(p)) folder[up(p)] }
    kind == "m" && path != "" && lost == "" {
      if (k in folder || "" in file) lost = path
      for (p = k; p != "" && lost == ""; p = up(p)) if (p in file) lost = path
    }
    END { if (lost != "") print lost }'
}

# any_case: "any-case" on a disk where A and a are one name, as git found it.
# Fails when git does not answer.
any_case() {
  local answer rc=0
  answer="$(git -C "$SOURCE" config --bool core.ignorecase)" || rc=$?
  ((rc < 2)) || return 1
  [[ "$answer" != true ]] || echo any-case
}

# in_the_way: the first file here that no stash keeps and that the files of
# GIT_COMMIT could replace or delete. Fails when git does not answer. A name
# with a line break counts as two, which can only find more.
in_the_way() {
  local theirs others hidden any
  theirs="$(git -C "$SOURCE" ls-tree -r --name-only -z "$GIT_COMMIT" | tr '\0' '\n')" || return 1
  others="$(git -C "$SOURCE" ls-files --others -z | tr '\0' '\n')" || return 1
  hidden="$(hidden_edits)" || return 1
  any="$(any_case)" || return 1
  { sed 's/^/t/' <<<"$theirs" && sed 's/^/m/' <<<"$others"$'\n'"$hidden"; } | first_clash "$any"
}

# keep_local_changes REF: what is not committed goes into a stash of its own
# before the files of GIT_COMMIT replace it, and stays in place until then.
# What git does not look at is in no stash, so it stops the restore when it is
# in the way. Returns 1 when the changes cannot be kept
# (proofs/Dotfiles/Restore.lean).
keep_local_changes() {
  local saved lost
  if ! lost="$(in_the_way)"; then
    log_error "Nothing was restored: git could not say which of your files are only here. See: git -C $SOURCE status"
    return 1
  fi
  if [[ -n "$lost" ]]; then
    log_error "Nothing was restored: $lost is not in git here, and the files of $1 could replace it. Move it away first."
    return 1
  fi
  if ! saved="$(git -C "$SOURCE" stash create "dot doctor restore --git $1")" ||
    ! { [[ -z "$saved" ]] || git -C "$SOURCE" stash store -m "dot doctor restore --git $1" "$saved"; }; then
    log_error "Nothing was restored: your uncommitted changes could not be saved. Commit them first."
    return 1
  fi
  # The whole hash: git takes a short one with digits only for a stash's number.
  [[ -z "$saved" ]] || log_info "Your uncommitted changes are saved; to get them back: git -C $SOURCE stash apply $saved"
}

restore_from_git() {
  local ref="$1"
  local dry_run="${2:-false}"

  resolve_git_target "$ref" || return 1

  log_info "Restoring from git ref: $ref"

  if $dry_run; then
    log_info "Dry run - showing changes:"
    git -C "$SOURCE" --no-pager diff "$GIT_COMMIT" --stat --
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
  exec bash "$SCRIPT_DIR/../../../plugins/doctor/libexec/rollback.sh" "${args[@]}" rollback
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

# The proofs' tests call the functions above by themselves.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  parse_args "$@"
  run_action
fi
