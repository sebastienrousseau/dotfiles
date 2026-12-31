#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Linux System Tuning (opt-in)
# Managed by chezmoi - https://github.com/sebastienrousseau/dotfiles
#
# Usage: DOTFILES_TUNING=1 DOTFILES_PROFILE=laptop ./linux.sh
# Profiles: laptop, desktop, server

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/ui.sh"
# shellcheck source=settings.sh
source "$SCRIPT_DIR/settings.sh"

ui_init
ui_header "Linux Tuning"

if [[ "${DOTFILES_TUNING:-0}" != "1" ]]; then
  ui_warn "Tuning" "disabled. Re-run with DOTFILES_TUNING=1"
  exit 0
fi

PROFILE="${DOTFILES_PROFILE:-laptop}"

if [[ "$PROFILE" != "laptop" && "$PROFILE" != "desktop" && "$PROFILE" != "server" ]]; then
  ui_err "DOTFILES_PROFILE" "must be laptop, desktop, or server (got: $PROFILE)"
  exit 1
fi

ui_info "Applying tuning" "$PROFILE profile"

# apply_sysctl KEY VALUE: set it; one that cannot be set goes in FAILED.
FAILED=()
apply_sysctl() {
  ui_info "Setting" "$1 = $2"
  sudo sysctl -w "$1=$2" >/dev/null 2>&1 || {
    ui_warn "Failed to set" "$1"
    FAILED+=("$1")
  }
}

# apply_settings: every row of the table (settings.sh), under its group.
apply_settings() {
  local group key value last=""
  while IFS='|' read -r group key value <&3; do
    [[ "$group" == "$last" ]] || ui_header "$group settings"
    last="$group"
    apply_sysctl "$key" "$value"
  done 3< <(tuning_linux "$PROFILE")
}

# persist_settings: the same table for the next boot.
persist_settings() {
  local group key value last="" text
  text="# Dotfiles system tuning, $PROFILE profile - auto-generated"$'\n'"# https://github.com/sebastienrousseau/dotfiles"
  while IFS='|' read -r group key value; do
    [[ "$group" == "$last" ]] || text+=$'\n\n'"# $group"
    last="$group"
    text+=$'\n'"$key = $value"
  done < <(tuning_linux "$PROFILE")
  sudo tee /etc/sysctl.d/99-dotfiles.conf >/dev/null <<<"$text" || {
    ui_err "Linux tuning" "not kept for the next start: /etc/sysctl.d/99-dotfiles.conf could not be written"
    exit 1
  }
}

if ! command -v sudo >/dev/null; then
  ui_warn "sudo" "not available; skipping sysctl tuning"
  exit 0
fi

apply_settings

ui_header "Persisting sysctl settings"

persist_settings

if ((${#FAILED[@]} > 0)); then
  ui_err "Linux tuning" "${#FAILED[@]} not set: ${FAILED[*]}"
  exit 1
fi
ui_ok "Linux tuning complete" "$PROFILE profile"
ui_info "Note" "Some settings require a reboot"
