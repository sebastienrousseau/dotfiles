#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Version Locks Summary
# Usage: dot tool list --locked

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"

ui_init

resolve_source_dir() {
  if [[ -n "${CHEZMOI_SOURCE_DIR:-}" && -d "$CHEZMOI_SOURCE_DIR" ]]; then
    printf "%s\n" "$CHEZMOI_SOURCE_DIR"
    return
  fi
  if [[ -d "${DOTFILES_DIR:-$HOME/.dotfiles}" ]]; then
    printf "%s\n" "${DOTFILES_DIR:-$HOME/.dotfiles}"
    return
  fi
  if [[ -d "$HOME/.local/share/chezmoi" ]]; then
    printf "%s\n" "$HOME/.local/share/chezmoi"
    return
  fi
  return 1
}

# deployable_root <repo>: resolve_source_dir returns the repo root, but since
# the defaults/ reorg the deployable tree lives under the .chezmoiroot subdir
# (defaults/). Descend into it so paths like dot_config/... resolve. (Without
# this the mise lookup below silently reported "config not found" on every run.)
deployable_root() {
  local subdir=""
  if [[ -f "$1/.chezmoiroot" ]]; then
    subdir="$(tr -d '[:space:]' <"$1/.chezmoiroot")"
  fi
  if [[ -n "$subdir" && -d "$1/$subdir" ]]; then
    printf '%s\n' "$1/$subdir"
  else
    printf '%s\n' "$1"
  fi
}

# list_mise_tools <config.toml>: "<tool><TAB><version>" per [tools] entry.
list_mise_tools() {
  # An inline table ({ version = "...", ... }) reports its version.
  awk -F= '
    /^\[tools\]/ {in_tools=1; next}
    /^\[/ {in_tools=0}
    /^[[:space:]]*(#|$)/ {next}
    in_tools && NF {
      if (match($0, /version = "[^"]*"/)) ver = substr($0, RSTART + 11, RLENGTH - 12)
      else { ver = $2; gsub(/"/, "", ver) }
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", ver)
      tool=$1
      gsub(/"|[[:space:]]+/, "", tool)
      if (tool != "") {
        printf "%s\t%s\n", tool, ver
      }
    }
  ' "$1"
}

print_mise_toolchain() {
  local mise_config="$cm_src/dot_config/mise/conf.d/00-dotfiles.toml" tool ver
  if [[ ! -f "$mise_config" ]]; then
    ui_warn "mise" "config not found"
    return 0
  fi
  list_mise_tools "$mise_config" | while IFS=$'\t' read -r tool ver; do
    ui_kv "$tool" "$ver"
  done
}

src_dir=$(resolve_source_dir)
cm_src="$(deployable_root "$src_dir")"

ui_header "Version Locks"

ui_section "mise toolchain"
print_mise_toolchain

ui_section "Node/Python pins"
# Chezmoi-tracked files (dot_*) live under $cm_src (defaults/) post-
# Phase-4b, NOT at repo root. Using $src_dir here silently rendered
# an empty section on every workstation.
if [[ -f "$cm_src/dot_node-version" ]]; then
  ui_kv "node" "$(cat "$cm_src/dot_node-version")"
fi
if [[ -f "$cm_src/dot_noderc.tmpl" ]]; then
  ui_kv "noderc" "$(sed -n '1p' "$cm_src/dot_noderc.tmpl")"
fi

ui_section "Package manager locks"
if [[ -f "$cm_src/dot_config/shell/Brewfile" ]]; then
  ui_kv "brew" "Brewfile present"
fi
if [[ -f "$cm_src/dot_config/shell/Brewfile.cli" ]]; then
  ui_kv "brew-cli" "Brewfile.cli present"
fi
# package.json (if any) is a repo-root artefact — use $src_dir.
if [[ -f "$src_dir/package.json" ]]; then
  ui_kv "node" "package.json version pinned"
fi

ui_section "Notes"
ui_info "Policy" "Prefer LTS and explicit pins for core runtimes"
ui_info "Update" "Edit defaults/dot_config/mise/conf.d/00-dotfiles.toml in the dotfiles source, then chezmoi apply (a pin in ~/.config/mise/config.toml overrides it)"
