#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles CLI - Shell Commands (moved from core.sh, diagnostics.sh, meta.sh
# and tools.sh, P2.1). plugins/shell/dot-shell maps the ADR-020 spellings
# onto these; aliases.sh sits beside it.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=aliases.sh
source "$SCRIPT_DIR/aliases.sh"

# _shell_clear_caches: remove what the shells keep from their tools, and
# nothing else (proofs/Dotfiles/Caches.lean): the names are those that the
# shells' own _cached_eval_clear removes. Fails when one of them stays.
_shell_clear_caches() {
  local base="${XDG_CACHE_HOME:-$HOME/.cache}" file kept=0
  ui_info "Cache" "Clearing shell initialization caches"
  for file in "$base/zsh"/*.{zsh,zsh.bin,zwc} "$base/bash"/*.{bash,bash.bin} \
    "$base/fish"/*-init.{fish,bin} "$base/nushell"/*.nu; do
    # A name without a file is a pattern that found none.
    [[ -e "$file" || -L "$file" ]] && [[ ! -d "$file" ]] || continue
    rm -f -- "$file" 2>/dev/null || kept=$((kept + 1))
  done
  ((kept == 0)) && return 0
  ui_err "Cache" "$kept file(s) in $base could not be removed: check who owns them"
  return 1
}

cmd_clean_cache() {
  dot_check_options "dot shell clean" "" "$@"
  _shell_clear_caches || return 1
  ui_info "Cache" "Cleared. Restart shell to regenerate"
}

cmd_history() {
  run_own_script "history-analysis.sh" "History analysis script" "$@"
}

cmd_prewarm() {
  local src_dir
  _shell_clear_caches || return 1
  src_dir="$(resolve_source_dir)"
  if [[ -z "$src_dir" || ! -f "$src_dir/plugins/shell/libexec/prewarm.sh" ]]; then
    ui_info "Cache" "Cleared. Each shell writes its own again at its next start"
    return 0
  fi
  ui_info "Cache" "Cleared. Regenerating..."
  bash "$src_dir/plugins/shell/libexec/prewarm.sh"
}

# The subcommands, each run by cmd_<name> (cache-refresh is prewarm's old
# name), and the banner section each showed in the module it came from.
_SHELL_COMMANDS="clean-cache history prewarm aliases alias-check"

# shell_banner SUBCOMMAND ARGS...
shell_banner() {
  case "${1:-}" in
    clean-cache) dot_ui_command_banner "Core" "$1" ;;
    history) dot_ui_command_banner "Diagnostics" "$@" ;;
    prewarm) dot_ui_command_banner "Meta" "$@" ;;
    *) dot_ui_command_banner "Tools" "${1:-}" ;;
  esac
}

# shell_main SUBCOMMAND ARGS... — run one subcommand, or refuse it.
shell_main() {
  local sub="${1:-}"
  [[ "$sub" != cache-refresh ]] || sub=prewarm
  if [[ "$sub" =~ ^[a-z-]+$ && " $_SHELL_COMMANDS " == *" $sub "* ]]; then
    shell_banner "$sub" "${@:2}"
    "cmd_${sub//-/_}" "${@:2}"
  else
    echo "Unknown shell command: ${1:-}" >&2
    exit 1
  fi
}

# Sourced (by tests), only the functions are defined.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  shell_main "$@"
fi
