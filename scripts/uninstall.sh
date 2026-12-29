#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Uninstall dotfiles and clean up all artifacts.

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'
[ -z "${NO_COLOR:-}" ] || RED='' GREEN='' YELLOW='' NC=''

log_info() { printf "${GREEN}[INFO]${NC} %s\n" "$*"; }
log_warn() { printf "${YELLOW}[WARN]${NC} %s\n" "$*"; }
log_error() { printf "${RED}[ERROR]${NC} %s\n" "$*" >&2; }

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
  for page in "$man1"/dot-*.1; do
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

# found <dir> <what> <git arguments...>: name what git prints, at most five
# lines of it. A git that fails cannot say that nothing is there.
found() {
  local dir="$1" what="$2" out
  shift 2
  if ! out="$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
    git --no-optional-locks --no-pager -C "$dir" "$@" 2>/dev/null)"; then
    printf '  git could not check for %s\n' "$what"
  elif [[ -n "$out" ]]; then
    printf '  %s: %s\n' "$what" "$(wc -l <<<"$out" | tr -d ' ')"
    head -n 5 <<<"$out" | sed 's/^/    /'
  fi
}

# local_work <dir>: what in <dir> may exist nowhere else; nothing when all of
# it is at the remote. A link holds nothing: only the link is deleted. The
# release tags stand for the remote in a clone of one tag, as install.sh makes.
local_work() {
  local dir="$1" listing link
  [[ ! -L "$dir" ]] || return 0
  if listing="$(ls -A "$dir" 2>/dev/null)" && [[ -z "$listing" ]]; then
    return 0
  fi
  if [[ ! -e "$dir/.git" ]]; then
    printf '  it is not a git checkout, so nothing says whether you have a copy\n'
    return 0
  fi
  found "$dir" "changed or new files" status --porcelain --untracked-files=normal --ignore-submodules=none
  found "$dir" "commits that are on no remote" log --oneline --no-decorate --no-show-signature \
    --branches HEAD --not --remotes '--tags=v[0-9]*'
  found "$dir" "stashes" stash list
  found "$dir" "ignored .env files" ls-files --others --ignored --exclude-standard -- ':(glob)**/.env' ':(glob)**/.env.*'
  for link in "$dir"/.git/worktrees/*/gitdir; do
    if [[ -f "$link" && -e "$(cat "$link")" ]]; then
      printf '  a worktree that needs it: %s\n' "$(sed 's|/\.git$||' "$link")"
    fi
  done
}

# remove_source <dir>: delete a checkout, unless it holds local work.
KEPT_SOURCES=""
remove_source() {
  local work
  [[ -e "$1" || -L "$1" ]] || return 0
  work="$(local_work "$1")"
  if [[ -z "$work" ]]; then
    log_info "Removing $1..."
    remove_tree "$1"
    return
  fi
  KEPT_SOURCES="$KEPT_SOURCES$1"$'\n'
  log_warn "Kept $1: it may hold work that is nowhere else."
  printf '%s\n' "$work"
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

echo ""
echo "Dotfiles Uninstall"
echo "=================="
echo ""
log_warn "This removes the dotfiles checkout, chezmoi's configuration, and dot's commands, caches and logs."
log_warn "The files applied to your home folder stay, and so do your age key and a checkout with work of your own."
echo ""

if [[ "${1:-}" != "--force" ]]; then
  printf "Continue? [y/N] "
  read -r confirm
  case "$confirm" in
    y | Y | yes) ;;
    *)
      echo "Aborted."
      exit 0
      ;;
  esac
fi

# chezmoi purge is not used: it deletes chezmoi's whole config directory,
# the age key with it. Its other removals are steps 2 and 3. Deployed
# files stay where they are, as they would after purge. A source directory
# configured elsewhere may be the user's own repository: it is named at the
# end, not deleted.
src_dir=""
if command -v chezmoi >/dev/null 2>&1; then
  src_dir="$(chezmoi source-path 2>/dev/null || true)"
fi

# 2. Remove the checkouts
remove_source "$HOME/.dotfiles"
remove_source "${XDG_DATA_HOME:-$HOME/.local/share}/chezmoi"

# 3. Remove chezmoi config, state and cache (the age key stays)
log_info "Removing chezmoi configuration..."
remove_chezmoi_config "${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi"
rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/chezmoi"

# 4. Remove dotfiles artifacts
log_info "Removing dotfiles artifacts..."
for bin in dot dot-ai dot-theme-sync tour ai_core ai-update antigravity git-ai-commit git-ai-diff; do
  rm -f "$HOME/.local/bin/$bin"
done

# 5. Remove shell caches
log_info "Removing shell caches..."
rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles"
rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/bash"
# zsh runs a compiled copy instead of the file beside it unless the file is
# newer, so a ~/.zshrc restored with its old date would be ignored.
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
rm -f "$HOME/.zshrc.zwc" "$config_home/zsh/.zshrc.zwc" "$config_home"/zsh/rc.d/*.zwc "$config_home"/shell/*.zwc

# 6. Remove state and logs
log_info "Removing state and logs..."
rm -rf "${XDG_STATE_HOME:-$HOME/.local/state}/dot" "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles.log"

# 7. Remove completions and man pages
remove_generated

name_left_source "$src_dir"

echo ""
log_info "Uninstall complete."
log_info "You may need to manually:"
log_info "  - Remove mise tools: mise implode"
log_info "  - Reset your shell: chsh -s /bin/zsh"
log_info "  - Restart your terminal"
