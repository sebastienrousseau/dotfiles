#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Uninstall dotfiles and clean up all artifacts.

# The functions can be sourced: uninstall_main runs only when this file does.

set -euo pipefail

case "${BASH_SOURCE[0]:-$0}" in
  */*) _UNINSTALL_ROOT="${BASH_SOURCE[0]%/*}/.." ;;
  *) _UNINSTALL_ROOT=.. ;;
esac
if [[ -r "$_UNINSTALL_ROOT/lib/dot/source-verify.sh" ]]; then
  # shellcheck source=../lib/dot/source-verify.sh
  source "$_UNINSTALL_ROOT/lib/dot/source-verify.sh"
fi
# The question; without this file there is none, and only --force goes on.
if [[ -r "$_UNINSTALL_ROOT/lib/dot/ui.sh" ]]; then
  # shellcheck source=../lib/dot/ui.sh
  source "$_UNINSTALL_ROOT/lib/dot/ui.sh"
fi

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'
[ -z "${NO_COLOR:-}" ] || GREEN='' YELLOW='' NC=''

log_info() { printf "${GREEN}[INFO]${NC} %s\n" "$*"; }
log_warn() { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }

# remove_generated: the completions and man pages chezmoi apply generates
# (so chezmoi does not track them). nushell's completions.nu stays: config.nu
# sources it, and nushell does not start without it. Of the dot-*.1 pages,
# only those carrying this project's version stamp go.
remove_generated() {
  local data="${XDG_DATA_HOME:-$HOME/.local/share}" man1="$HOME/.local/share/man/man1" page
  log_info "Removing shell completions and man pages..."
  rm -f "$data/zsh/completions/_dot" "$data/bash-completion/completions/dot"
  rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/fish/completions/dot.fish"
  rm -rf "$data/dot/completions"
  rm -f "$man1/dot.1"
  for page in "$man1"/dot-*.1 "$man1"/dot-*.1dot; do
    if [[ -f "$page" ]] && grep -q '"dotfiles v' "$page"; then
      rm -f "$page"
    fi
  done
}

# remove_tree <dir>: rm -rf, retried once. On macOS Finder or a sync client
# can drop a .DS_Store into a directory while rm -rf empties it, failing
# "Directory not empty".
remove_tree() {
  rm -rf "$1" 2>/dev/null || {
    sleep 0.2
    rm -rf "$1"
  }
}

# plain_git <dir> <git arguments...>: git there, whatever the caller's
# environment names, writing nothing. <dir> is a checkout, or a git folder by
# itself, whose files may be gone. git never looks for a repository above it.
plain_git() {
  local dir="$1"
  shift
  [[ -e "$dir/.git" ]] || set -- --git-dir=. --work-tree=. "$@"
  env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE GIT_CEILING_DIRECTORIES="${dir%/*}" \
    git --no-optional-locks --no-pager -C "$dir" "$@" 2>/dev/null
}

# found <dir> <what> <git arguments...>: name what git prints, at most five
# lines of it. A git that fails cannot say that nothing is there.
found() {
  local dir="$1" what="$2" out
  shift 2
  if ! out="$(plain_git "$dir" "$@")"; then
    printf '  git could not check for %s\n' "$what"
  elif [[ -n "$out" ]]; then
    printf '  %s: %s\n' "$what" "$(wc -l <<<"$out" | tr -d ' ')"
    head -n 5 <<<"$out" | sed 's/^/    /'
  fi
}

# release_tags <dir>: the tags that stand for the remote, as in a clone of one
# release that install.sh makes: those the maintainer signed. Any other tag may
# be the user's own, on commits that were never pushed. Only tags that no
# remote branch reaches are asked about, since each costs a signature check.
release_tags() {
  local ref tag
  local -a beyond=()
  declare -F _dot_maintainer_signed >/dev/null || return 0
  while IFS= read -r ref; do
    beyond+=("--no-merged=$ref")
  done < <(plain_git "$1" for-each-ref --format='%(refname)' refs/remotes)
  while IFS= read -r tag; do
    ! _dot_maintainer_signed "$1" tag "$tag" || printf 'refs/tags/%s\n' "$tag"
  done < <(plain_git "$1" for-each-ref ${beyond[@]+"${beyond[@]}"} --format='%(refname:lstrip=2)' 'refs/tags/v[0-9]*')
}

# local_commits <dir>: commits that no remote branch and no release has,
# whatever still holds them: a branch, a tag, a detached HEAD, or only the
# reflog, as after a commit --amend.
local_commits() {
  local tag
  local -a remote=(--remotes) line=(log --oneline --no-decorate --no-show-signature)
  while IFS= read -r tag; do remote+=("$tag"); done < <(release_tags "$1")
  found "$1" "commits that are on no remote" "${line[@]}" --exclude=refs/stash --all --not "${remote[@]}"
  found "$1" "older commits that only git's reflog holds" "${line[@]}" --reflog --not --all "${remote[@]}"
}

# What dot, its tools and the system leave in a checkout by themselves.
IGNORED_LEFTOVERS=('**/.DS_Store' '**/._*' '**/__pycache__/**' '**/*.pyc' 'share/man/man1/*.1' 'share/man/man1/*.1dot' 'share/completions/**'
  'defaults/dot_local/share/dot-ai/dot-ai' 'defaults/dot_local/share/dot-ai-tui/dot-ai-tui' 'defaults/dot_local/share/dot-ui/dot-ui'
  'defaults/dot_local/share/dot-ai/target/**' 'defaults/dot_local/share/dot-ai-tui/target/**' 'defaults/dot_local/share/dot-ui/target/**'
  'defaults/dot_local/share/dot-mcp/dot-mcp')

# hidden_files <dir>: changed or new files that git status leaves out.
hidden_files() {
  local pattern out
  local -a but=()
  for pattern in "${IGNORED_LEFTOVERS[@]}"; do but+=(":(top,exclude,glob)$pattern"); done
  found "$1" "ignored files" ls-files --others --ignored --exclude-standard -- ':/' "${but[@]}"
  if ! out="$(plain_git "$1" ls-files -v)"; then
    printf '  git could not check for files it was told not to compare\n'
  elif out="$(grep '^[a-zS] ' <<<"$out")"; then
    printf '  files git was told not to compare: %s\n' "$(wc -l <<<"$out" | tr -d ' ')"
    head -n 5 <<<"$out" | sed 's/^. /    /'
  fi
}

# linked_worktrees <git folder>: worktrees elsewhere that work only while it is
# there. Their path may be relative to the folder it is written in.
linked_worktrees() {
  local link path
  for link in "$1"/worktrees/*/gitdir; do
    [[ -f "$link" ]] || continue
    path="$(cat "$link")"
    [[ "$path" == /* ]] || path="${link%/*}/$path"
    [[ ! -e "$path" ]] || printf '  a worktree that needs it: %s\n' "$(sed 's|/\.git$||' <<<"$path")"
  done
}

# file_work <checkout>, commit_work <checkout or git folder> <git folder>
file_work() {
  found "$1" "changed or new files" status --porcelain --untracked-files=normal --ignore-submodules=none
  hidden_files "$1"
}
commit_work() {
  local_commits "$1"
  found "$1" "stashes" stash list
  linked_worktrees "$2"
}

# files_of <git folder>: where its files are checked out, if they are.
files_of() {
  local tree
  if [[ "$1" == */.git ]]; then
    tree="${1%/.git}"
  else
    tree="$(plain_git "$1" config core.worktree)" || return 0
    [[ "$tree" == /* ]] || tree="$1/$tree"
  fi
  [[ ! -e "$tree/.git" ]] || (cd "$tree" && pwd -P)
}

# repository_work <git folder> <dir>: the same for one repository inside <dir>.
repository_work() {
  local tree work
  tree="$(files_of "$1")"
  work="$(
    [[ -z "$tree" ]] || file_work "$tree"
    commit_work "$1" "$1"
  )"
  [[ -n "$work" ]] || return 0
  [[ -n "$tree" ]] || tree="$1"
  printf '  in the repository %s:\n' "${tree#"$2"/}"
  sed 's/^/  /' <<<"$work"
}

# inner_work <dir>: the same for every other repository in <dir>: a submodule,
# one inside a submodule, one that was switched off (git keeps its commits in
# .git/modules when its folder is empty), or a clone. Git's own list of
# submodules has only the first kind, so this looks for the git folders.
inner_work() {
  local dir path repo all
  dir="$1"
  if path="$(cd "$1" && pwd -P)"; then
    dir="$path"
  fi
  all="$(find "$dir" -type d -name objects 2>/dev/null)" ||
    printf '  not every folder in it could be read, so nothing says whether you have a copy\n'
  while IFS= read -r path; do
    repo="${path%/objects}"
    [[ "$repo" != "$dir/.git" ]] || continue
    [[ -e "$repo/HEAD" || -d "$repo/refs" ]] || continue
    repository_work "$repo" "$dir"
  done < <(LC_ALL=C sort <<<"$all")
}

# local_work <dir>: what in <dir> may exist nowhere else; nothing when all of
# it is at the remote (proofs/Dotfiles/Uninstall.lean). A link holds nothing:
# only the link is deleted.
local_work() {
  local dir="$1" listing
  [[ -e "$dir" && ! -L "$dir" ]] || return 0
  if listing="$(ls -A "$dir" 2>/dev/null)" && [[ -z "$listing" ]]; then
    return 0
  fi
  if [[ ! -e "$dir/.git" ]]; then
    printf '  it is not a git checkout, so nothing says whether you have a copy\n'
    return 0
  fi
  file_work "$dir"
  commit_work "$dir" "$dir/.git"
  inner_work "$dir"
}

# remove_source <dir> <local work>: delete a checkout, unless it holds some.
KEPT_SOURCES=""
remove_source() {
  [[ -e "$1" || -L "$1" ]] || return 0
  if [[ -z "$2" ]]; then
    log_info "Removing $1..."
    remove_tree "$1"
    return
  fi
  KEPT_SOURCES="$KEPT_SOURCES$1"$'\n'
  log_warn "Kept $1: it may hold work that is nowhere else."
  printf '%s\n' "$2"
  log_warn "Push or copy what you need, then delete it: rm -rf -- $(printf '%q' "$1")"
}

# name_left_source <dir>: name chezmoi's source directory when it is still
# there, unless remove_source has said so already.
name_left_source() {
  local kept
  [[ -n "$1" && -d "$1" ]] || return 0
  while IFS= read -r kept; do
    [[ -z "$kept" || "$1/" != "$kept"/* ]] || return 0
  done <<<"$KEPT_SOURCES"
  log_warn "Left in place: $1 (chezmoi's source directory; delete it yourself if you no longer need it)"
}

# remove_chezmoi_config <dir>: remove chezmoi's config directory but keep
# any age identity in it (a file with an AGE-SECRET-KEY line, whatever its
# name): without it the secrets this setup encrypted cannot be decrypted,
# and nothing else holds a copy.
remove_chezmoi_config() {
  local f
  [[ -d "$1" ]] || return 0
  while IFS= read -r -d '' f; do
    if grep -q '^AGE-SECRET-KEY-' "$f" 2>/dev/null; then
      log_warn "Kept your age key: $f (delete it once you no longer need the secrets it decrypts)"
    else
      rm -f "$f"
    fi
  done < <(find "$1" ! -type d -print0)
  find "$1" -depth -type d -empty -delete 2>/dev/null || true
}

# sha256_of <file>: its SHA-256.
sha256_of() {
  { sha256sum "$1" 2>/dev/null || shasum -a 256 "$1" 2>/dev/null; } | cut -d' ' -f1
}

# is_as_applied <file>: chezmoi wrote it, and it has not changed since.
is_as_applied() {
  local written
  [[ -f "$1" && ! -L "$1" ]] || return 1
  written="$(chezmoi state get --bucket=entryState --key="$1" 2>/dev/null)" || return 1
  written="$(grep -oE '"contentsSHA256": *"[0-9a-f]{64}"' <<<"$written" | grep -oE '[0-9a-f]{64}')" || return 1
  [[ "$(sha256_of "$1")" == "$written" ]]
}

# decide_commands: put dot's commands that are as they were applied in
# OLD_COMMANDS, and name the others: an edited one, or one of the same name
# that is not ours, stays.
OLD_COMMANDS=()
decide_commands() {
  local name file
  for name in dot dot-theme-sync tour ai_core ai-update antigravity git-ai-commit git-ai-diff; do
    file="$HOME/.local/bin/$name"
    [[ -e "$file" || -L "$file" ]] || continue
    if is_as_applied "$file"; then
      OLD_COMMANDS+=("$file")
    else
      log_warn "Kept $file: it is not as dot wrote it (delete it yourself if you no longer need it)"
    fi
  done
}

# agreed [--force|-f]: told not to ask, or a person said yes.
agreed() {
  local answer=0
  case "${1:-}" in -f | --force) return 0 ;; esac
  if ! command -v ui_confirm >/dev/null 2>&1; then
    log_warn "Nothing was removed: this copy cannot ask. To go ahead without being asked, add --force"
    exit 1
  fi
  ui_confirm "Continue?" n || answer=$?
  ((answer)) || return 0
  ui_not_agreed "$answer" --force || exit 1
  exit 0
}

# remove_caches_and_state: dot's own caches, state and logs. Its backups, in
# the data folder, stay.
remove_caches_and_state() {
  local cache="${XDG_CACHE_HOME:-$HOME/.cache}" config="${XDG_CONFIG_HOME:-$HOME/.config}"
  log_info "Removing shell caches..."
  rm -rf "${cache:?}/dotfiles" "${cache:?}/zsh" "${cache:?}/bash"
  # zsh runs a compiled copy instead of the file beside it unless the file is
  # newer, so a ~/.zshrc restored with its old date would be ignored.
  rm -f "$HOME/.zshrc.zwc" "$config/zsh/.zshrc.zwc" "$config"/zsh/rc.d/*.zwc "$config"/shell/*.zwc
  log_info "Removing state and logs..."
  rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/dot" "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
  rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles.log"
}

# uninstall_everything: decide first, delete after. What the commands were is
# in chezmoi's state, and what signed a release in the first checkout, so both
# are read before anything goes.
# chezmoi purge is not used: it deletes chezmoi's whole config directory, the
# age key with it. Deployed files stay where they are, as they would after
# purge. A source directory configured elsewhere may be the user's own
# repository: it is named at the end, not deleted.
uninstall_everything() {
  local main="$HOME/.dotfiles" other="${XDG_DATA_HOME:-$HOME/.local/share}/chezmoi" src_dir main_work other_work
  src_dir="$(chezmoi source-path 2>/dev/null)" || src_dir=""
  main_work="$(local_work "$main")"
  other_work="$(local_work "$other")"
  decide_commands

  remove_source "$main" "$main_work"
  remove_source "$other" "$other_work"
  log_info "Removing chezmoi configuration..."
  remove_chezmoi_config "${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi"
  rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/chezmoi"
  log_info "Removing dotfiles artifacts..."
  [[ ${#OLD_COMMANDS[@]} -eq 0 ]] || rm -f "${OLD_COMMANDS[@]}"
  remove_caches_and_state
  remove_generated
  name_left_source "$src_dir"
}

uninstall_main() {
  local name
  printf '\nDotfiles Uninstall\n==================\n\n'
  log_warn "This removes the dotfiles checkout, chezmoi's configuration, and dot's commands, caches and logs."
  log_warn "The files applied to your home folder stay, and so do your age key and a checkout with work of your own."
  echo ""
  agreed "${1:-}"
  uninstall_everything
  echo ""
  log_info "Uninstall complete."
  log_info "You may need to manually:"
  for name in dot-ui dot-ai dot-ai-tui dot-mcp dot-policy; do
    [[ ! -e "$HOME/.local/bin/$name" ]] || log_info "  - Remove a helper program that dot installed: rm ~/.local/bin/$name"
  done
  log_info "  - Remove mise tools: mise implode"
  log_info "  - Reset your shell: chsh -s /bin/zsh"
  log_info "  - Restart your terminal"
}

if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
  uninstall_main "$@"
fi
