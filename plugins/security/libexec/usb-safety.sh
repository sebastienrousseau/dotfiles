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

security_begin "USB Safety" "USB safety" DOTFILES_USB_SAFETY "${DOTFILES_USB_SAFETY:-}" "$@"

_apply_linux_usb_safety() {
  if ! command -v gsettings >/dev/null; then
    ui_err "gsettings" "not found"
    exit 1
  fi
  ui_info "Disabling" "GNOME automount for removable media"
  security_try gsettings set org.gnome.desktop.media-handling automount false
  security_try gsettings set org.gnome.desktop.media-handling automount-open false
}

case "$(dot_platform_id)" in
  linux | wsl)
    _apply_linux_usb_safety
    security_confirm usb
    ;;
  macos)
    ui_info "macOS" "no CLI toggle for USB automount"
    ui_info "Use" "System Settings > General > Login Items > External disks"
    ;;
  *)
    ui_err "Unsupported OS" "USB safety"
    exit 1
    ;;
esac
