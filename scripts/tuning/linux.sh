#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Linux System Tuning (opt-in)
# Managed by chezmoi - https://github.com/sebastienrousseau/dotfiles
#
# Usage: DOTFILES_TUNING=1 DOTFILES_PROFILE=laptop ./linux.sh
# Profiles: laptop, desktop, server

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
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

apply_sysctl() {
  local key="$1"
  local value="$2"
  if command -v sudo >/dev/null; then
    ui_info "Setting" "$key = $value"
    sudo sysctl -w "$key=$value" >/dev/null 2>&1 || ui_warn "Failed to set" "$key"
  fi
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

# persist_sysctls: the same settings for the next boot.
persist_sysctls() {
  sudo tee /etc/sysctl.d/99-dotfiles.conf >/dev/null <<'EOF'
# Dotfiles system tuning - auto-generated
# https://github.com/sebastienrousseau/dotfiles

# File system
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 512
fs.file-max = 2097152

# Memory (adjust vm.swappiness per profile)
vm.vfs_cache_pressure = 50

# TCP Keepalive
net.ipv4.tcp_keepalive_time = 60
net.ipv4.tcp_keepalive_intvl = 10
net.ipv4.tcp_keepalive_probes = 6
net.ipv4.tcp_fastopen = 3

# TCP Performance
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.core.somaxconn = 4096
net.core.netdev_max_backlog = 4096
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15

# Security
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.icmp_ignore_bogus_error_responses = 1
net.ipv4.tcp_syncookies = 1
EOF
}

if ! command -v sudo >/dev/null; then
  ui_warn "sudo" "not available; skipping sysctl tuning"
  exit 0
fi

apply_settings

ui_header "Persisting sysctl settings"

if command -v sudo >/dev/null; then
  persist_sysctls
fi

ui_ok "Linux tuning complete" "$PROFILE profile"
ui_info "Note" "Some settings require a reboot"
