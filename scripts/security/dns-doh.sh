#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot security dns apply`: encrypt DNS. systemd-resolved speaks DNS over TLS,
# not DNS over HTTPS, and `resolvectl` only sets a link until it reconnects,
# so the setting goes in a file of its own that resolved reads at each start.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
# shellcheck source=../../lib/dot/platform.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/platform.sh"

DRY_RUN=0
for arg in "$@"; do
  case "$arg" in --dry-run | -n) DRY_RUN=1 ;; esac
done
_run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then ui_info "[dry-run]" "$*"; else "$@"; fi
}

CONF=/etc/systemd/resolved.conf.d/99-dotfiles-dns.conf

# dns_conf: Cloudflare's resolvers for every name, over TLS or not at all.
dns_conf() {
  printf '%s\n' '# dot security dns apply' '[Resolve]' \
    'DNS=1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com' 'DNSOverTLS=yes' 'Domains=~.'
}

# dns_undo: as it was, when resolved does not start with the new setting.
dns_undo() {
  sudo rm -f "$CONF"
  sudo systemctl restart systemd-resolved || true
  ui_err "systemd-resolved" "did not start with it; the setting is removed again"
  exit 1
}

apply_resolved() {
  if ! systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    ui_err "systemd-resolved" "not running, so it answers no program here"
    exit 1
  fi
  ui_info "Enabling" "DNS over TLS in systemd-resolved (Cloudflare)"
  _run_cmd sudo mkdir -p "${CONF%/*}"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    ui_info "[dry-run]" "write $CONF"
    dns_conf
  else
    sudo tee "$CONF" >/dev/null <<<"$(dns_conf)"
  fi
  _run_cmd sudo systemctl restart systemd-resolved || dns_undo
  ui_info "Check" "dot security dns show"
  ui_info "Undo" "sudo rm $CONF && sudo systemctl restart systemd-resolved"
}

ui_init
ui_header "Encrypted DNS"

if [[ "$DRY_RUN" -eq 1 ]]; then
  ui_info "Mode" "dry-run (no changes will be made)"
elif [ "${DOTFILES_DOH:-}" != "1" ]; then
  ui_warn "Encrypted DNS" "disabled by default"
  ui_info "Re-run" "DOTFILES_DOH=1"
  exit 1
fi

case "$(dot_platform_id)" in
  linux | wsl)
    apply_resolved
    ;;
  macos)
    ui_info "Configure" "DNS over HTTPS in your browser"
    exit 0
    ;;
  *)
    ui_err "Unsupported OS" "encrypted DNS"
    exit 1
    ;;
esac
