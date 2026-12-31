#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Configure system firewall with secure defaults.
##
## Enables firewall with deny-by-default policy and minimal exceptions.
## Requires explicit opt-in via DOTFILES_FIREWALL=1 to prevent accidental
## lockouts.
##
## # Usage
## DOTFILES_FIREWALL=1 dot security firewall apply
##
## # Dependencies
## - macOS: socketfilterfw (built-in)
## - Linux: ufw (Uncomplicated Firewall)
##
## # Platform Notes
## ### Platform: macOS
## - Enables Application Firewall via socketfilterfw
## - Enables stealth mode (no ICMP responses)
## - Allows signed applications
##
## ### Platform: Linux
## - Configures UFW with deny incoming / allow outgoing
## - Allows OpenSSH to prevent lockout
## - Requires ufw package installed
##
## # Security
## **Requires sudo.**
##
## # Side Effects
## - Modifies system firewall rules
## - May block existing connections
##
## # Idempotency
## Safe to run repeatedly. Applies same rules each time.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/platform.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/platform.sh"
# shellcheck source=confirm.sh
source "$SCRIPT_DIR/confirm.sh"

# load_rules: ufw's setting is on; its unit has to run for the rules to be
# there, now and after a restart.
load_rules() {
  case "$(_sec_unit ufw.service)" in
    off | enabled) security_need sudo systemctl enable --now ufw.service ;;
  esac
}

security_begin "Firewall" "Firewall" DOTFILES_FIREWALL "${DOTFILES_FIREWALL:-}" "$@"

case "$(dot_platform_id)" in
  macos)
    ui_info "Enabling" "macOS firewall"
    security_need sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setglobalstate on
    security_need sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setallowsigned on
    security_need sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setallowsignedapp on
    security_need sudo /usr/libexec/ApplicationFirewall/socketfilterfw --setstealthmode on
    ;;
  linux | wsl)
    if command -v ufw >/dev/null; then
      ui_info "Enabling" "UFW"
      security_need sudo ufw default deny incoming
      security_need sudo ufw default allow outgoing
      security_need sudo ufw allow OpenSSH
      security_need sudo ufw --force enable
      load_rules
    else
      ui_err "ufw" "not installed; re-run after install"
      exit 1
    fi
    ;;
  *)
    ui_err "Unsupported OS" "firewall setup"
    exit 1
    ;;
esac
security_confirm firewall
