#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# Dotfiles Release Script
# Orchestrates a new release: version bump, changelog, tag, and push
# Usage: ./scripts/ops/release.sh [patch|minor] [--dry-run]
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
# shellcheck source=../../lib/dot/log.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/log.sh"
export DOT_COMMAND="release"
ui_init
BOLD="${BOLD:-}"
NC="${NC:-}"

log_info() { ui_info "$@"; }
log_success() { ui_ok "$@"; }
log_warn() { ui_warn "$@"; }
log_error() { ui_err "$@"; }
log_step() {
  echo ""
  ui_section "$*"
}

# Cross-platform sed in-place (BSD vs GNU)
sed_in_place() {
  if sed --version >/dev/null 2>&1; then
    sed -i "$@" # GNU
  else
    sed -i '' "$@" # BSD (macOS)
  fi
}

usage() {
  local current
  current=$(current_version)
  local next_patch
  next_patch=$(bump_version "$current" "patch")
  local next_minor
  next_minor=$(bump_version "$current" "minor")

  cat <<EOF
Dotfiles Release Tool

Usage: $(basename "$0") [BUMP_TYPE] [OPTIONS]

Bump Types:
  patch         Increment patch version ($current → $next_patch) [default]
  minor         Increment minor version ($current → $next_minor)

Options:
  -n, --dry-run   Show what would be done without making changes
  -h, --help      Show this help message

Steps performed:
  1. Verify clean working tree and up-to-date branch
  2. Update the canonical dotfiles_version and regenerate version surfaces
  3. Update CHANGELOG.md with new version header
  4. Create signed commit and tag
  5. Push commit and tag to origin

Examples:
  $(basename "$0")              # Patch release
  $(basename "$0") minor        # Minor release
  $(basename "$0") --dry-run    # Preview patch release

EOF
}

# Get the current version from the canonical chezmoi data manifest.
current_version() {
  sed -nE 's/^[[:space:]]*dotfiles_version[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' \
    "$PROJECT_ROOT/defaults/.chezmoidata.toml" | head -n 1
}

# Bump version string
bump_version() {
  local current="$1" bump_type="$2"
  local major minor patch
  IFS='.' read -r major minor patch <<<"$current"

  case "$bump_type" in
    patch) patch=$((patch + 1)) ;;
    minor)
      minor=$((minor + 1))
      patch=0
      ;;
    *)
      log_error "Unknown bump type: $bump_type"
      exit 1
      ;;
  esac

  echo "${major}.${minor}.${patch}"
}

# commit_and_tag <version>: the signed release commit and tag. The installer
# trusts only the signers embedded in install.sh, so a tag signed with any
# other key installs nowhere (as one release did): check it before pushing;
# on failure the gate deletes the tag and set -e stops the release.
commit_and_tag() {
  local version="$1"
  log_step "Create signed commit and tag"
  git add -A
  git commit -S -m "chore(release): v${version}"
  git tag -s "v${version}" -m "dotfiles v${version}"
  "$SCRIPT_DIR/../../tools/ci/verify-release-tag.sh" --delete-on-failure "v${version}" "$PROJECT_ROOT"
  log_success "Committed and tagged v${version}"
}

# push_release <version> <branch>: push the branch and its tag, once confirmed.
push_release() {
  local version="$1" branch="$2" response
  log_step "Push to origin"
  read -rp "Push v${version} to origin/$branch? [y/N] " response
  if [[ "$response" =~ ^[Yy]$ ]]; then
    git push origin "$branch" --follow-tags
    log_success "Pushed v${version} to origin"
  else
    log_warn "Skipped push. Run manually:"
    echo "  git push origin $branch --follow-tags"
  fi
}

# acquire_release_lock: one release at a time (flock on fd 9 where available);
# a second run exits 0.
acquire_release_lock() {
  local lock_dir
  lock_dir="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
  if [[ ! -d "$lock_dir" || ! -w "$lock_dir" ]]; then
    lock_dir="${TMPDIR:-/tmp}"
  fi
  LOCK_FILE="$lock_dir/dotfiles-release.lock"
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$LOCK_FILE"
    if ! flock -n 9; then
      ui_warn "Already running" "Another release is in progress"
      exit 75
    fi
  fi
}

# insert_before <start> <file> <text>: put text above the first line that
# begins with start. sed's i command drops a last empty line on macOS.
insert_before() {
  local out
  out="$(TEXT="$3" awk -v start="$1" \
    '!done && index($0, start) == 1 { print ENVIRON["TEXT"]; done = 1 } { print }' "$2")"
  printf '%s\n' "$out" >"$2"
}

_update_changelog() {
  local changelog="$1" current_version="$2" new_version="$3" today="$4"
  if [[ ! -f "$changelog" ]]; then
    log_warn "CHANGELOG.md not found, skipping"
    return 0
  fi
  insert_before "## [${current_version}]" "$changelog" "## [${new_version}] - ${today}

### Changed

- Version bump to v${new_version}.
"
  insert_before "[${current_version}]:" "$changelog" \
    "[${new_version}]: https://github.com/sebastienrousseau/dotfiles/compare/v${current_version}...v${new_version}"
  log_success "Added [${new_version}] section to CHANGELOG.md"
}

# parse_release_args <argument>...: set main's bump_type and dry_run.
parse_release_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      patch | minor)
        bump_type="$1"
        shift
        ;;
      -n | --dry-run)
        dry_run=1
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        log_error "Unknown argument: $1"
        usage
        exit 1
        ;;
    esac
  done
}

# resolve_versions: set main's current_version and new_version.
resolve_versions() {
  current_version=$(current_version)
  if [[ ! "$current_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    log_error "Invalid or missing canonical dotfiles_version: ${current_version:-<empty>}"
    exit 1
  fi
  new_version=$(bump_version "$current_version" "$bump_type")
}

print_release_banner() {
  printf '%b\n' "${BOLD}Dotfiles Release${NC}"
  echo "  Current:  v${current_version}"
  echo "  Next:     v${new_version} (${bump_type})"
  echo ""
  if [[ "$dry_run" == "1" ]]; then
    log_warn "DRY-RUN MODE — no changes will be made"
    echo ""
  fi
}

require_clean_tree() {
  if [[ -n "$(git status --porcelain)" ]]; then
    log_error "Working tree is not clean. Commit or stash changes first."
    exit 1
  fi
  log_success "Working tree clean"
}

# confirm_release_branch: set main's branch; ask when it is not the usual one.
confirm_release_branch() {
  local response
  branch=$(git branch --show-current)
  if [[ "$branch" != "master" && "$branch" != "main" ]]; then
    log_warn "On branch '$branch' — releases typically happen from master/main"
    read -rp "Continue anyway? [y/N] " response
    [[ "$response" =~ ^[Yy]$ ]] || exit 0
  fi
  log_success "On branch: $branch"
}

# require_current_branch <branch>: nothing on origin that is not here.
require_current_branch() {
  local behind
  git fetch origin "$1" --quiet
  behind=$(git rev-list --count "HEAD..origin/$1" 2>/dev/null || echo "0")
  if [[ "$behind" -gt 0 ]]; then
    log_error "Branch is $behind commit(s) behind origin. Pull first."
    exit 1
  fi
  log_success "Branch is up to date with origin"
}

# require_unused_tag <version>
require_unused_tag() {
  local existing_release_commit
  if git show-ref --verify --quiet "refs/tags/v$1"; then
    existing_release_commit="$(git rev-list -n 1 "v$1")"
    log_error "Tag v$1 already exists at ${existing_release_commit}; release tags are immutable."
    exit 1
  fi
  log_success "Tag v$1 is available"
}

# print_release_plan <current> <new>: what a dry run would have done.
print_release_plan() {
  log_step "Would perform the following"
  log_info "1. Set canonical dotfiles_version: $1 → $2"
  log_info "2. Regenerate version surfaces with version-sync.sh"
  log_info "3. Add v$2 header to CHANGELOG.md"
  log_info "4. Commit: 'chore(release): v$2'"
  log_info "5. Tag: v$2 (signed)"
  log_info "6. Push commit and tag to origin"
  echo ""
  log_success "Dry run complete"
}

# sync_version <current> <new>: the canonical version and generated surfaces.
sync_version() {
  log_step "Update canonical version and regenerate release metadata"
  if [[ ! -x "$SCRIPT_DIR/../version-sync.sh" ]]; then
    log_error "version-sync.sh not found"
    exit 1
  fi
  bash "$SCRIPT_DIR/../version-sync.sh" --force "$2" 2>&1 | tail -3
  log_success "Canonical version and generated surfaces: $1 → $2"
}

main() {
  local bump_type="patch" dry_run=0
  local current_version="" new_version="" branch=""

  parse_release_args "$@"
  acquire_release_lock

  cd "$PROJECT_ROOT"
  dot_log info "release_start" "bump_type=$bump_type"
  resolve_versions
  print_release_banner

  # ── Step 1: Preflight checks ─────────────────────────────────
  log_step "Preflight checks"
  require_clean_tree
  confirm_release_branch
  require_current_branch "$branch"
  require_unused_tag "$new_version"

  if [[ "$dry_run" == "1" ]]; then
    print_release_plan "$current_version" "$new_version"
    exit 0
  fi

  # ── Step 2: Update the canonical version and generated surfaces ─
  sync_version "$current_version" "$new_version"

  # ── Step 3: Update CHANGELOG ──────────────────────────────────
  log_step "Update CHANGELOG.md"
  _update_changelog "$PROJECT_ROOT/CHANGELOG.md" "$current_version" "$new_version" "$(date +%Y-%m-%d)"

  # The version and changelog now describe the candidate release. Validate
  # every live surface and fail before committing if this immutable tag has
  # ever been used, even if it currently resolves to HEAD.
  log_step "Validate release identity"
  bash "$SCRIPT_DIR/../release-preflight" --require-untagged
  log_success "Release identity is unique and consistent"

  # ── Step 5: Commit and tag ────────────────────────────────────
  commit_and_tag "$new_version"

  # ── Step 6: Push ──────────────────────────────────────────────
  push_release "$new_version" "$branch"

  echo ""
  dot_log info "release_end" "version=$new_version"
  log_success "Release v${new_version} complete"
}

# Run main when executed; tests source the file to drive its steps.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
