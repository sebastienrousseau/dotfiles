#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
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

# stop_reporter UNIT: stop it, now and at each start; false when it is not
# installed. The units are those that security_read looks at
# (proofs/Dotfiles/Protect.lean).
stop_reporter() {
  [[ "$(_sec_unit "$1")" != absent ]] || return 1
  security_try sudo systemctl disable --now "$1" 2>/dev/null
}

# stop_participating: popularity-contest's own setting, which cron obeys too.
stop_participating() {
  ! _sec_participates || security_try sudo sed -i 's/^[[:space:]]*PARTICIPATE[[:space:]]*=.*/PARTICIPATE="no"/' \
    "${DOT_ETC:-/etc}/popularity-contest.conf"
}

disable_ubuntu_reporting() {
  ui_info "Disabling" "Ubuntu crash reporting (whoopsie/apport)"
  stop_reporter whoopsie.service || true
  # Something else may start apport again, unless it is masked.
  ! stop_reporter apport.service || security_try sudo systemctl mask apport.service 2>/dev/null
  ui_info "Disabling" "popularity-contest"
  stop_reporter popularity-contest.timer || true
  stop_participating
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
