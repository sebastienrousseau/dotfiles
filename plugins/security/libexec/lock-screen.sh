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

lock_gnome() {
  if ! command -v gsettings >/dev/null; then
    ui_err "gsettings" "not found"
    exit 1
  fi
  ui_info "Enabling" "screen lock and idle timeout"
  security_try gsettings set org.gnome.desktop.screensaver lock-enabled true
  security_try gsettings set org.gnome.desktop.session idle-delay 300
  security_try gsettings set org.gnome.desktop.screensaver lock-delay 0
}

lock_macos() {
  ui_info "Enabling" "lock on sleep and screensaver (macOS)"
  security_try defaults write com.apple.screensaver askForPassword -int 1
  security_try defaults write com.apple.screensaver askForPasswordDelay -int 0
  # 5-minute idle timeout
  security_try defaults -currentHost write com.apple.screensaver idleTime -int 300
}

security_begin "Lock Screen" "Lock screen" DOTFILES_LOCK "${DOTFILES_LOCK:-}" "$@"

case "$(dot_platform_id)" in
  linux | wsl)
    lock_gnome
    security_confirm lock
    ;;
  macos)
    lock_macos
    security_confirm lock || {
      ui_info "By hand" "System Settings, Lock Screen: require the password after the screen saver begins"
      exit 1
    }
    ;;
  *)
    ui_err "Unsupported OS" "lock screen hardening"
    exit 1
    ;;
esac
