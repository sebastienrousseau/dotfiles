#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Pre-warm shell initialization caches for ultra-fast startup.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/probe.sh" # dot_probe
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/lock.sh" # dot_lock_link
# Every host tool below runs under this wall-clock limit (seconds): one that
# never answers is skipped instead of stalling `chezmoi apply` or a test.
PREWARM_TIMEOUT="${DOTFILES_PREWARM_TIMEOUT:-30}"
export DOT_COMMAND="prewarm"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}"
mkdir -p "$CACHE_DIR"

# Prevent concurrent execution. The lock lives in XDG_RUNTIME_DIR when it is
# usable, else in the cache this run warms. A machine-wide /tmp lock let any
# other prewarm (another user's, another HOME's) make this one stand down,
# and let another user block it.
_prewarm_lock_base() {
  if [[ -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" && -w "$XDG_RUNTIME_DIR" ]]; then
    printf '%s\n' "$XDG_RUNTIME_DIR"
  else
    printf '%s\n' "$CACHE_DIR"
  fi
}

# _prewarm_lock: 0 when this run holds the lock. flock where it exists; a
# link that names this process where it does not (macOS ships no flock).
_prewarm_lock() {
  local file
  file="$(_prewarm_lock_base)/dotfiles-prewarm.lock"
  if command -v flock >/dev/null 2>&1; then
    exec 9>"$file"
    flock -n 9
    return
  fi
  LOCK_LINK="$file.pid"
  dot_lock_link "$LOCK_LINK" || return 1
  trap 'rm -f "$LOCK_LINK"' EXIT
}

if ! _prewarm_lock; then
  ui_warn "Already running" "Another instance is active"
  exit 0
fi

mkdir -p "$CACHE_DIR/"{zsh,bash,fish,nushell}

ui_header "Pre-warming Shell Caches"

warm_tool() {
  local tool="$1"
  local cmd="$2"
  local shell="$3"
  local ext="$4"

  local cache_file="$CACHE_DIR/$shell/$tool-init.$ext"
  local tmp_file="${cache_file}.tmp.$$"

  if command -v "$tool" >/dev/null 2>&1; then
    if dot_probe "$PREWARM_TIMEOUT" bash -c "$cmd" >"$tmp_file" 9>&- && [ -s "$tmp_file" ]; then
      mv "$tmp_file" "$cache_file"
      ui_ok "$tool" "Cached for $shell"
    else
      rm -f "$tmp_file"
      ui_warn "$tool" "Failed to cache for $shell"
    fi
  fi
}

# _starship_dir BIN: for a starship in mise's installs/<tool>/<version>, the
# directory that keeps holding it when mise prunes that version:
# installs/<tool>/latest where that is this version, else mise's shims. The
# shells' own _cached_eval_stable_dir does the same.
_starship_dir() {
  [[ "$1" == */installs/*/*/* ]] || return 0
  local root="${1%/installs/*}" rest="${1##*/installs/}"
  local tool="${rest%%/*}" sub
  rest="${rest#*/}"
  sub="/${rest#*/}"
  if [[ "$root/installs/$tool/latest" -ef "$root/installs/$tool/${rest%%/*}" ]]; then
    printf '%s\n' "$root/installs/$tool/latest${sub%/*}"
  elif [[ -x "$root/shims/${1##*/}" ]]; then
    printf '%s\n' "$root/shims"
  fi
}

# starship writes the first copy of itself on PATH into the init it prints. A
# version's own directory there breaks the prompt once mise prunes it, so
# STARSHIP runs it with one that outlasts the version first on PATH.
STARSHIP=starship
_find_starship() {
  local bin dir
  bin="$(command -v starship)" || return 0
  if [[ "$bin" == */shims/starship ]]; then
    bin="$(dot_probe "$PREWARM_TIMEOUT" mise which starship)" || return 0
  fi
  bin="$(readlink -f -- "$bin" 2>/dev/null || printf '%s' "$bin")"
  dir="$(_starship_dir "$bin")"
  # shellcheck disable=SC2016 # $PATH expands when warm_tool runs the command
  [[ -z "$dir" ]] || STARSHIP="$(printf 'PATH=%q:"$PATH" %q' "$dir" "$bin")"
}
_find_starship

ui_section "Zsh"
# Not mise, in any shell: its activation embeds the PATH of the shell that
# ran it. zsh and fish write their mise cache themselves, with that PATH
# replaced by $PATH (_cached_eval_generate); a copy cached here would pin this
# script's PATH into every later shell. bash never reads one. Clear stale
# copies, then have zsh and fish write theirs again through their own
# _cached_eval, so the caches are fresh before the next shell (and `dot
# doctor`) looks.
rm -f "$CACHE_DIR/zsh/mise-init.zsh" "$CACHE_DIR/zsh/mise-init.zsh.zwc" "$CACHE_DIR/zsh/mise-init.zsh.bin" \
  "$CACHE_DIR/bash/mise-init.bash" "$CACHE_DIR/bash/mise-init.bin" \
  "$CACHE_DIR/fish/mise-init.fish" "$CACHE_DIR/fish/mise-init.bin"

# _warm_mise SHELL CMD...: run CMD (the shell with its own config) to write
# SHELL's mise cache; a shell without the dotfiles' _cached_eval writes none
# and leaves it to its next start.
_warm_mise() {
  local shell="$1"
  shift
  command -v mise >/dev/null 2>&1 && command -v "$shell" >/dev/null 2>&1 || return 0
  dot_probe "$PREWARM_TIMEOUT" "$@" >/dev/null 9>&- || true
  if [ -s "$CACHE_DIR/$shell/mise-init.$shell" ]; then
    ui_ok "mise" "Cached for $shell"
  else
    ui_warn "mise" "Not cached for $shell; its next start writes it"
  fi
}
_warm_mise zsh zsh -i -c '_cached_eval mise-init mise activate zsh'
warm_tool "starship" "$STARSHIP init zsh" "zsh" "zsh"
warm_tool "zoxide" "zoxide init zsh" "zsh" "zsh"
warm_tool "atuin" "atuin init zsh --disable-up-arrow" "zsh" "zsh"
warm_tool "fzf" "fzf --zsh" "zsh" "zsh"
warm_tool "direnv" "direnv hook zsh" "zsh" "zsh"

ui_section "Bash"
warm_tool "starship" "$STARSHIP init bash --print-full-init" "bash" "bash"
warm_tool "zoxide" "zoxide init bash" "bash" "bash"
warm_tool "atuin" "atuin init bash --disable-up-arrow" "bash" "bash"
warm_tool "fzf" "fzf --bash" "bash" "bash"
warm_tool "direnv" "direnv hook bash" "bash" "bash"

ui_section "Fish"
_warm_mise fish fish -c '_cached_eval mise activate fish'
warm_tool "starship" "$STARSHIP init fish --print-full-init" "fish" "fish"
warm_tool "zoxide" "zoxide init fish" "fish" "fish"
warm_tool "atuin" "atuin init fish" "fish" "fish"
warm_tool "fzf" "fzf --fish" "fish" "fish"
warm_tool "direnv" "direnv hook fish" "fish" "fish"

ui_section "Nushell"
# _warm_nu TOOL CMD FILE: cache TOOL's nushell init (CMD) as FILE.
_warm_nu() {
  local tmp
  command -v "$1" >/dev/null 2>&1 || return 0
  tmp="$CACHE_DIR/nushell/$3.tmp.$$"
  if dot_probe "$PREWARM_TIMEOUT" bash -c "$2" >"$tmp" && [ -s "$tmp" ]; then
    mv "$tmp" "$CACHE_DIR/nushell/$3"
    ui_ok "$1" "Cached for nushell"
  else
    rm -f "$tmp"
    ui_warn "$1" "Failed to cache for nushell"
  fi
}
_warm_nu starship "$STARSHIP init nu" starship.nu
_warm_nu zoxide "zoxide init nushell" zoxide.nu
_warm_nu atuin "atuin init nu" atuin.nu

# --- Completions ---
ui_section "Shell completions"
ZSH_COMP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/zsh/completions"
mkdir -p "$ZSH_COMP_DIR"

_prewarm_completion() {
  local name="$1" cmd="$2"
  shift 2
  local out="${ZSH_COMP_DIR}/_${name}"
  if command -v "$cmd" >/dev/null 2>&1; then
    # Replaced only by complete output: a hung or failed run keeps the old file.
    if dot_probe "$PREWARM_TIMEOUT" "$cmd" "$@" >"$out.tmp.$$" && [ -s "$out.tmp.$$" ]; then
      mv "$out.tmp.$$" "$out"
      ui_ok "$name" "completion generated"
    else
      rm -f "$out.tmp.$$"
    fi
  fi
}

_prewarm_completion "gh" "gh" completion -s zsh
_prewarm_completion "just" "just" --completions zsh
_prewarm_completion "chezmoi" "chezmoi" completion zsh
_prewarm_completion "kubectl" "kubectl" completion zsh
_prewarm_completion "mise" "mise" completion zsh
_prewarm_completion "atuin" "atuin" gen-completions --shell zsh

ui_header "Cache Pre-warming Complete"
dot_log info "prewarm_complete"
