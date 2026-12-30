#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by ai.sh; inherits set -euo pipefail
# The `dot ai` status screen: rows from the probe cache, the offer to
# install missing CLIs (gum chooser, native installers, mise) and the
# launcher. Sourced by plugins/ai/libexec/ai.sh.

# _ai_status_rows <entries...>: one row per CLI from the status cache;
# fills the caller's installed (name|bin|role) and missing (name|bin).
_ai_status_rows() {
  local entry category role name bin desc ver current_category="" row st_installed st_ver
  for entry in "$@"; do
    IFS='|' read -r category role name bin desc <<<"$entry"
    if [[ "$category" != "$current_category" ]]; then
      echo ""
      ui_section "$category"
      current_category="$category"
    fi
    # One awk over the cache row; no row reads as not installed. Not < <( ): in
    # bash 3.2 its end interrupts the row that is being printed, which is an error.
    row="$(awk -F'\t' -v b="$bin" '$1==b{print $2"\t"$3;exit}' "$AI_STATUS_CACHE_FILE" 2>/dev/null)" || true
    IFS=$'\t' read -r st_installed st_ver <<<"$row"
    if [[ "$st_installed" == "1" ]]; then
      ver="${st_ver:-installed}"
      [[ "$bin" == "claude" ]] && ver="${ver%% *}"
      ui_ok "$name" "$ver — $desc"
      installed+=("$name|$bin|$role")
    else
      ui_info "$name" "— $desc (not installed)"
      missing+=("$name|$bin")
    fi
  done
}

# _ai_install_one <name> <bin>: install one chosen tool and report it.
_ai_install_one() {
  local rc=0
  ai_install_tool "$2" "$1" || rc=$?
  ai_install_report "$2" "$1" "$rc"
}

# _ai_pick_missing: append the missing entries the user ticks in gum to the
# caller's _ai_to_install.
_ai_pick_missing() {
  local entry name bin picked selected
  local -a choices=()
  for entry in "${missing[@]}"; do
    IFS='|' read -r name bin <<<"$entry"
    choices+=("$name")
  done
  picked=$(printf '%s\n' "${choices[@]}" |
    gum choose --no-limit --header "Select providers to install (Space to toggle, Enter to confirm)") || picked=""
  [[ -n "$picked" ]] || return 0
  while IFS= read -r selected; do
    [[ -z "$selected" ]] && continue
    for entry in "${missing[@]}"; do
      IFS='|' read -r name bin <<<"$entry"
      if [[ "$name" == "$selected" ]]; then
        _ai_to_install+=("$entry")
      fi
    done
  done <<<"$picked"
}

# _ai_can_offer: missing CLIs and a person at a terminal to ask. mise is not
# required up front: native installers do without it, and ai_prepare offers
# mise itself when a chosen tool needs it.
_ai_can_offer() {
  [[ ${#missing[@]} -gt 0 ]] && dot_can_ask
}

# _ai_choose_install: fill the caller's _ai_to_install through gum (none, a
# choice, or all); without its menu, ask yes or no.
_ai_choose_install() {
  local action=""
  if ! ui_gum_menu_ok; then
    dot_consent "Install the ${#missing[@]} missing AI tool(s)?" && _ai_to_install=("${missing[@]}")
    return 0
  fi
  action=$(printf '%s\n' "Skip" "Choose which to install" "Install all" |
    gum choose --header "Missing AI providers — install via mise?") || action=""
  case "$action" in
    "Install all") _ai_to_install=("${missing[@]}") ;;
    "Choose which to install") _ai_pick_missing ;;
  esac
}

# _ai_offer_install: offer to install the missing CLIs via mise.
_ai_offer_install() {
  local entry name bin
  local -a _ai_to_install=()
  _ai_can_offer || return 0
  echo ""
  _ai_choose_install
  [[ ${#_ai_to_install[@]} -gt 0 ]] || return 0
  echo ""
  local -a _ai_bins=()
  for entry in "${_ai_to_install[@]}"; do _ai_bins+=("${entry#*|}"); done
  ai_prepare "${_ai_bins[@]}" || return 0
  for entry in "${_ai_to_install[@]}"; do
    IFS='|' read -r name bin <<<"$entry"
    _ai_install_one "$name" "$bin"
  done
  # Invalidate cache after installs
  rm -f "$AI_STATUS_CACHE_FILE"
  echo ""
  ui_ok "Done" "Run 'dot ai' again to see updated status"
}

# _ai_launch_menu: pick an installed CLI with gum and exec it.
_ai_launch_menu() {
  local entry name bin role pick
  local -a choices=()
  ui_info "Launch" "Select an AI CLI to start"
  for entry in "${installed[@]}"; do
    IFS='|' read -r name bin role <<<"$entry"
    choices+=("$(printf '%-16s — %s' "$name" "$role")")
  done
  pick=$(printf '%s\n' "${choices[@]}" | gum choose --header "Select an AI CLI") || true
  [ -n "$pick" ] || return 0
  pick="${pick%% — *}"
  pick="${pick%"${pick##*[![:space:]]}"}"
  for entry in "${installed[@]}"; do
    IFS='|' read -r name bin role <<<"$entry"
    if [ "$name" = "$pick" ]; then
      echo ""
      ui_info "Starting" "$name ($bin)"
      dot_sandbox_prepare "$bin" || return
      exec ${DOT_SANDBOX[@]+"${DOT_SANDBOX[@]}"} "$bin"
    fi
  done
}
