#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Which dotfiles tree a script outside the command line reads its data from.
# Sourced by plugins/theme/libexec/{switch,wallpaper-sync,rebuild-themes}.sh; inherits
# set -euo pipefail. Bash 3.2 compatible; defines functions only.

[[ -n "${_DOT_SOURCE_TREE_LOADED:-}" ]] && return 0
_DOT_SOURCE_TREE_LOADED=1
# The settings that came with this very library, for a script that must work
# in a damaged tree and so loads no more than this file.
# shellcheck disable=SC2034 # plugins/doctor/libexec/health.sh reads it
_DOT_SOURCE_DATA="${BASH_SOURCE[0]%/*}/../../defaults/.chezmoidata.toml"

## dot_source_is_mise <path> — succeed when <path> (a dotfiles tree, or chezmoi's
## source path) lies in mise's install of the dotfiles.
dot_source_is_mise() {
  case "$1" in
    */installs/github-sebastienrousseau-dotfiles/*) return 0 ;;
    *) return 1 ;;
  esac
}

## dot_source_tree — Print the dotfiles tree a script reads.
## Usage: dot_source_tree <own-tree>
## Checks (in order): $CHEZMOI_SOURCE_DIR, $DOTFILES_DIR, <own-tree> when mise
## installed it, ~/.dotfiles, ~/.local/share/chezmoi. Beside a mise install,
## ~/.dotfiles is a checkout that chezmoi does not read. A $DOTFILES_DIR in
## another release of the mise install is left over from a session that began
## before an update, so <own-tree> comes first.
## Exit: 1 when there is none.
dot_source_tree() {
  local dir own="" named="${DOTFILES_DIR:-}"
  if dot_source_is_mise "$1"; then
    own="$1"
    ! dot_source_is_mise "$named" || named=""
  fi
  for dir in "${CHEZMOI_SOURCE_DIR:-}" "$named" "$own" "$HOME/.dotfiles" "$HOME/.local/share/chezmoi"; do
    if [[ -n "$dir" && -d "$dir" ]]; then
      printf '%s\n' "$dir"
      return 0
    fi
  done
  return 1
}

## dot_source_tree_or_say — dot_source_tree, or say on stderr that there is none.
## Usage: dot_source_tree_or_say <own-tree>
dot_source_tree_or_say() {
  dot_source_tree "$1" && return 0
  printf 'No dotfiles source was found (DOTFILES_DIR, ~/.dotfiles, ~/.local/share/chezmoi). See: chezmoi source-path\n' >&2
  return 1
}

## dot_chezmoi_tree — Print the dotfiles tree that chezmoi itself names as its
## source. Whatever resets a checkout or replaces its files takes this one and
## no other: a guess (an environment variable, ~/.dotfiles, the tree the script
## is in) can be a checkout with work in it that nothing here applies.
## Exit: 1 without chezmoi, or when the source it names is not there.
dot_chezmoi_tree() {
  local dir
  dir="$(chezmoi source-path 2>/dev/null)" || return 1
  [[ ! -f "${dir%/*}/.chezmoiroot" ]] || dir="${dir%/*}"
  [[ "$dir" == /* && -d "$dir" ]] || return 1
  (cd "$dir" && pwd -P)
}

## dot_home_without_source — Whether chezmoi names a source that is not there:
## nobody set up dotfiles in this account. An image with ready-made files is so.
## Without chezmoi: whether there is neither a source nor its configuration.
## Exit: 1 when the source is there, or chezmoi gives no answer.
dot_home_without_source() {
  local dir
  if ! command -v chezmoi >/dev/null 2>&1; then
    [[ ! -d "${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi" ]] && ! dot_source_tree "" >/dev/null
    return
  fi
  dir="$(chezmoi source-path 2>/dev/null)" || return 1
  [[ "$dir" == /* && ! -d "$dir" ]]
}

## dot_no_source_here — dot_home_without_source, asked once.
dot_no_source_here() {
  [[ -n "${_DOT_NO_SOURCE:-}" ]] || {
    _DOT_NO_SOURCE=no
    ! dot_home_without_source || _DOT_NO_SOURCE=yes
  }
  [[ "$_DOT_NO_SOURCE" == yes ]]
}

## dot_no_source_hint — What to do in an account without dotfiles, in one line.
dot_no_source_hint() {
  printf "no dotfiles are set up in this account; 'dot config init <github-user>' sets them up\n"
}

## dot_program_hint <program> — How to get <program>, which is missing here: by
## an apply where dotfiles are set up, else from its own repository.
dot_program_hint() {
  if ! dot_home_without_source; then
    printf "not installed; 'dot apply' installs it\n"
  elif [[ "$1" == dot-ai-* ]]; then
    printf 'comes with the dotfiles; %s\n' "$(dot_no_source_hint)"
  else
    printf 'not installed; https://github.com/sebastienrousseau/%s says how to get it\n' "$1"
  fi
}

## dot_applied_tree — Print the dotfiles tree to read what is applied from.
## Usage: dot_applied_tree <own-tree>
## That is dot_chezmoi_tree, or without it dot_source_tree <own-tree>. Only for
## reading: see dot_chezmoi_tree.
## Exit: 1 when there is none.
dot_applied_tree() {
  dot_chezmoi_tree || dot_source_tree "$1"
}

## dot_source_without_git <tree> — Say in one line why <tree>, chezmoi's source
## or empty, has no commit to go back to, and what to use instead.
dot_source_without_git() {
  if [[ -z "$1" ]]; then
    printf 'chezmoi names no dotfiles source here, so there is nothing to go back in. See: chezmoi source-path\n'
  elif dot_source_is_mise "$1/"; then
    printf 'The dotfiles were installed by mise, so there is no git history to go back to. To put back the files the last update changed: dot doctor rollback\n'
  else
    printf 'Not a git repository: %s\n' "$1"
  fi
}

## dot_launcher_keep_running — After files were put back: when ~/.local/bin/dot
## starts a release that is not there any more, which an update of a mise
## install removes, have it start the tree that chezmoi names, and print the
## folder that is gone. Without this there is no dot to undo the rollback with.
## Exit: 1 when the launcher works, or nothing can be done about it.
dot_launcher_keep_running() {
  local launcher="$HOME/.local/bin/dot" gone tree text
  gone="$(sed -n 's/^exec "\(.*\)\/defaults\/\.\.\/bin\/dot" .*/\1/p' "$launcher" 2>/dev/null)" || return 1
  [[ -n "$gone" && ! -x "$gone/bin/dot" ]] || return 1
  tree="$(dot_chezmoi_tree)" && [[ -x "$tree/bin/dot" ]] || return 1
  text="$(GONE="$gone" TREE="$tree" awk '
    (at = index($0, ENVIRON["GONE"])) { $0 = substr($0, 1, at - 1) ENVIRON["TREE"] substr($0, at + length(ENVIRON["GONE"])) }
    { print }' "$launcher")" || return 1
  printf '%s\n' "$text" >"$launcher" && printf '%s\n' "$gone"
}
