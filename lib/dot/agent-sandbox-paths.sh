#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by agent-sandbox.sh; inherits its caller's options. Where a path of
# the sandbox's plan is, as the kernel sees it. Bash 3.2 compatible.

# _sbx_path REL: where the home-relative REL is, by the variables that move
# its directory.
_sbx_path() {
  local path="$HOME/$1"
  case "$1" in
    .claude/*) path="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/${1#*/}" ;;
    .codex/*) path="${CODEX_HOME:-$HOME/.codex}/${1#*/}" ;;
    .config/*) path="${XDG_CONFIG_HOME:-$HOME/.config}/${1#*/}" ;;
    .local/share/*) path="${XDG_DATA_HOME:-$HOME/.local/share}/${1#*/*/}" ;;
    .local/state/*) path="${XDG_STATE_HOME:-$HOME/.local/state}/${1#*/*/}" ;;
  esac
  printf '%s\n' "$path"
}

# _sbx_follow PATH: the file a chain of symlinks ends at, in REPLY.
_sbx_follow() {
  local link
  REPLY="$1"
  # -e: a chain that loops, or ends nowhere, is not followed.
  while [[ -L "$REPLY" && -e "$REPLY" ]]; do
    link="$(readlink "$REPLY")"
    case "$link:$REPLY" in
      /*) ;;
      *:*/*) link="${REPLY%/*}/$link" ;;
    esac
    REPLY="$link"
  done
}

# _sbx_real PATH: PATH with every symlink followed, as the kernel sees it: a
# rule about a link would miss what it points to. Of a missing path, the
# folders that are there: it can be made while the agent runs.
_sbx_real() {
  local REPLY
  _sbx_resolve "$1" && printf '%s\n' "$REPLY"
}

# _sbx_resolve PATH: _sbx_real in REPLY.
_sbx_resolve() {
  local path name
  _sbx_follow "${1%/}"
  path="$REPLY"
  # With the slash: / itself is an empty path here.
  if [[ -d "$path/" ]]; then
    _sbx_folder "$path/"
    return
  fi
  name="${path##*/}"
  case "$path" in
    */*) path="${path%/*}" ;;
    *) path=. ;;
  esac
  if [[ -e "${path:-/}/$name" ]]; then _sbx_folder "${path:-/}"; else _sbx_resolve "${path:-/}"; fi
  REPLY="${REPLY%/}/$name"
}

# _sbx_folder DIR: where the folder DIR is, every symlink followed, in REPLY.
# A plan asks about the same few folders a hundred times, and each answer
# costs a process, so the answers are kept.
_SBX_ASKED_DIRS=() _SBX_FOUND_DIRS=()
_sbx_folder() {
  local i
  for ((i = 0; i < ${#_SBX_ASKED_DIRS[@]}; i++)); do
    [[ "${_SBX_ASKED_DIRS[i]}" != "$1" ]] || {
      REPLY="${_SBX_FOUND_DIRS[i]}"
      return 0
    }
  done
  REPLY="$(cd -P "$1" && pwd -P)" || return
  _SBX_ASKED_DIRS+=("$1") _SBX_FOUND_DIRS+=("$REPLY")
}

# _sbx_git_leads GIT: the files that tell git where a repository and its
# configuration are, of GIT and of each worktree it has, one per line. One
# that names another place makes git run what the configuration there says.
_sbx_git_leads() {
  local dir
  for dir in "$1" "$1"/worktrees/*; do
    [[ -d "$dir" ]] || continue
    printf '%s\n' "$dir/commondir" "$dir/config.worktree"
    [[ "$dir" == "$1" ]] || printf '%s\n' "$dir/gitdir"
  done
}

# _sbx_fill: make the protected paths that are not there or empty, saying what
# their program takes for granted without them. bubblewrap can only lay a lock on
# what is there, and the agent could make what is not.
_sbx_fill() {
  local path
  [[ -z "$SBX_SHOWS" ]] || return 0
  for path in ${SBX_PROTECT[@]+"${SBX_PROTECT[@]}"}; do
    [[ -s "$path" || -d "$path" || -L "$path" ]] || _sbx_fill_one "$path" 2>/dev/null || true
  done
}

_sbx_fill_one() {
  case "$1" in
    */worktrees/*/commondir | */worktrees/*/gitdir) ;; # git wrote them, or it is no worktree
    */commondir) printf '.\n' >"$1" ;;
    *.json | *.jsonc) printf '{}\n' >"$1" ;;
    # Continue does not start with an empty one.
    */.continue/config.yaml) printf 'name: Local\nversion: 0.0.1\nschema: v1\n' >"$1" ;;
    *.toml | *.yaml | *.md | */config | */config.worktree) : >"$1" ;;
    *) mkdir -p "$1" ;;
  esac
}
