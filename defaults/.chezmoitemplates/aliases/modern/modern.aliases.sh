# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Modern Tooling Aliases (Rust Replacements) & Listing

# ls and cat keep the behaviour of the tools they are named after: eza and bat
# draw them on a terminal, and only for options that mean the same to both.
# In a pipe, or with any other option (-t, -r, -S ...), the real tool runs.

# The real ls, with its colours on a terminal (macOS takes them from CLICOLOR).
_dot_real_ls() {
  case "${OSTYPE:-}" in
    linux*) command ls --color=auto "$@" ;;
    *) command ls "$@" ;;
  esac
}

# _dot_eza_knows ARG...: 0 when ls and eza read every option the same way.
_dot_eza_knows() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --) return 0 ;;
      --* | -*[!laA1dRFh]*) return 1 ;;
    esac
  done
}

# _dot_ll_sorts ARG...: 0 when an option sorts, which eza spells another way.
_dot_ll_sorts() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --*) ;;
      -*[tScX]*) return 0 ;;
    esac
  done
  return 1
}

dot_ls() {
  if [ -t 1 ] && command -v eza >/dev/null && _dot_eza_knows "$@"; then
    eza --sort Name --icons --group-directories-first "$@"
  else
    _dot_real_ls "$@"
  fi
}

dot_ll() {
  if _dot_ll_sorts "$@"; then
    _dot_real_ls -lA "$@"
  elif command -v eza >/dev/null; then
    eza -alF --sort Name --icons --group-directories-first "$@"
  else
    command ls -lA "$@"
  fi
}

dot_la() {
  if _dot_ll_sorts "$@"; then
    _dot_real_ls -A "$@"
  elif command -v eza >/dev/null; then
    eza -a --sort Name --icons --group-directories-first "$@"
  else
    command ls -a "$@"
  fi
}

dot_lt() {
  if command -v eza >/dev/null; then
    eza -aT --sort Name --icons --group-directories-first "$@"
  else
    command ls -R "$@"
  fi
}

dot_lr() {
  if command -v eza >/dev/null; then
    eza -alF --recurse --sort Name --icons --group-directories-first "$@"
  else
    command ls -lAR "$@"
  fi
}

dot_lra() {
  if command -v eza >/dev/null; then
    eza -alF --recurse --all --sort Name --icons --group-directories-first "$@"
  else
    command ls -lAR "$@"
  fi
}

dot_lta() {
  if command -v eza >/dev/null; then
    eza -aT --all --sort Name --icons --group-directories-first "$@"
  else
    command ls -aR "$@"
  fi
}

alias ls='dot_ls'
alias l='dot_ls'
alias ll='dot_ll'
alias la='dot_la'
alias lt='dot_lt'
alias lr='dot_lr'
alias lra='dot_lra'
alias lta='dot_lta'
alias llm='command ls -ltA'
alias lx='command ls -la'

# cat with colours: bat on a terminal, without a pager; the real cat in a pipe
# or with any option.
dot_cat() {
  local arg
  [ -t 1 ] || {
    command cat "$@"
    return
  }
  for arg in "$@"; do
    case "$arg" in
      -?*)
        command cat "$@"
        return
        ;;
    esac
  done
  if command -v bat >/dev/null; then
    bat --paging=never "$@"
  elif command -v batcat >/dev/null; then
    batcat --paging=never "$@"
  else
    command cat "$@"
  fi
}
alias cat='dot_cat'

# Whether ripgrep prints for these words what grep prints: a pattern of plain
# words, since the two write patterns differently, options that mean the same
# to both, and files that are there, or folders after -r.
_dot_rg_knows() {
  local deep=""
  while [ $# -gt 0 ]; do
    case "$1" in
      -*[!rinwlvH]* | -) return 1 ;;
      -*r*) deep=1 ;;
      -*) ;;
      *) break ;;
    esac
    shift
  done
  case "${1:-}" in
    "" | *[!A-Za-z0-9_\ -]*) return 1 ;;
  esac
  shift
  if [ -n "$deep" ]; then
    _dot_all_are -d "$@"
  else
    [ $# -gt 0 ] && _dot_all_are -f "$@"
  fi
}

# _dot_all_are <-d|-f> [name...]: whether each is a folder, or a file, and none
# could be read as an option.
_dot_all_are() {
  local kind="$1" name
  shift
  for name in "$@"; do
    case "$name" in -*) return 1 ;; esac
    test "$kind" "$name" || return 1
  done
}

# grep, by ripgrep where that is the same but faster: on a terminal, for plain
# words. It reads hidden and ignored files too, as grep does.
dot_grep() {
  local arg
  if [ ! -t 1 ] || ! command -v rg >/dev/null || ! _dot_rg_knows "$@"; then
    command grep --color=auto "$@"
    return
  fi
  local -a words
  words=(--no-config --no-heading --no-line-number -uuu)
  for arg in "$@"; do
    # ripgrep reads folders without -r, which means "replace" to it.
    case "$arg" in
      -r) continue ;;
      -*r*) arg="${arg//r/}" ;;
    esac
    words+=("$arg")
  done
  command rg "${words[@]}"
}
alias grep='dot_grep'

# Zoxide (Replacement for cd)
# Initialized in .zshrc via query
if command -v zoxide >/dev/null; then
  alias zz='zoxide'
  alias zq='zoxide query'
fi

# Modern repo and package workflow helpers.
_modern_workflow_aliases() {
  if command -v mise >/dev/null; then
    alias ms='mise'
    alias msi='mise install'
    alias msu='mise upgrade'
    alias msl='mise ls'
  fi

  if command -v nix >/dev/null; then
    alias nx='nix'
    alias nxs='nix shell'
    alias nxf='nix flake'
    alias nxu='nix flake update'
  fi

  if command -v just >/dev/null; then
    alias j='just'
    alias jl='just --list'
  fi

  if command -v rg >/dev/null; then
    alias rgi='rg --hidden --glob "!.git"'
  fi

  if command -v jq >/dev/null; then
    alias jqc='jq -C'
  fi

  if command -v yq >/dev/null; then
    alias yqv='yq eval'
  fi

  if command -v direnv >/dev/null; then
    alias de='direnv'
    alias dea='direnv allow'
  fi

  if command -v gh >/dev/null; then
    alias ghpr='gh pr view --web'
    alias ghck='gh pr checks'
  fi

  if command -v podman >/dev/null; then
    alias p='podman'
    alias pc='podman compose'
  fi
}
_modern_workflow_aliases

# FZF helper (preview with bat when available).
if command -v fzf >/dev/null; then
  alias fz='fzf --preview "bat --color=always --style=numbers {} 2>/dev/null | head -500 || cat {} 2>/dev/null | head -500"'
fi

# Zellij (modern terminal workspace manager)
if command -v zellij >/dev/null; then
  alias zj='zellij'
fi
