#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"
# shellcheck source=../../lib/dot/platform.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/platform.sh"
# shellcheck source=confirm.sh
source "$SCRIPT_DIR/confirm.sh"

disable_ubuntu_reporting() {
  ui_info "Disabling" "Ubuntu crash reporting (whoopsie/apport)"
  security_try sudo systemctl disable --now whoopsie 2>/dev/null
  security_try sudo systemctl disable --now apport 2>/dev/null
  security_try sudo systemctl mask apport 2>/dev/null
  ui_info "Disabling" "popularity-contest"
  security_try sudo systemctl disable --now popularity-contest 2>/dev/null
}

disable_macos_analytics() {
  ui_info "Disabling" "macOS analytics"
  security_try sudo defaults write /Library/Application\ Support/CrashReporter/DiagnosticMessagesHistory.plist AutoSubmit -bool false
  security_try sudo defaults write /Library/Application\ Support/CrashReporter/DiagnosticMessagesHistory.plist ThirdPartyDataSubmit -bool false
}

security_begin "Telemetry" "Telemetry" DOTFILES_TELEMETRY "${DOTFILES_TELEMETRY:-}" "$@"

case "$(dot_platform_id)" in
  linux | wsl)
    disable_ubuntu_reporting
    security_confirm telemetry
    ;;
  macos)
    disable_macos_analytics
    security_confirm telemetry
    ;;
  *)
    ui_err "Unsupported OS" "telemetry kill"
    exit 1
    ;;
esac
