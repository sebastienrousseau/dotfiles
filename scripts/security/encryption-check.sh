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

check_filevault() {
  local status
  if ! command -v fdesetup >/dev/null; then
    ui_err "fdesetup" "not found"
    exit 1
  fi
  status=$(fdesetup status || true)
  echo "$status"
  if grep -qi "FileVault is On" <<<"$status"; then
    ui_ok "FileVault" "On"
    exit 0
  fi
  ui_warn "FileVault" "appears to be off"
  exit 1
}

# mentions_luks <lsblk-output>
mentions_luks() {
  if command -v rg >/dev/null; then
    echo "$1" | rg -i "crypto|luks" >/dev/null
  else
    echo "$1" | grep -Ei "crypto|luks" >/dev/null
  fi
}

check_luks() {
  local lsblk_output
  if ! command -v lsblk >/dev/null; then
    # Without lsblk there is no probe to read. Say so, and use a status
    # distinct from both verdicts: 0 encrypted, 1 not encrypted, 2 unknown.
    ui_warn "lsblk" "not found; cannot determine encryption status"
    exit 2
  fi
  lsblk_output=$(lsblk -f)
  if mentions_luks "$lsblk_output"; then
    ui_ok "LUKS" "encrypted block device detected"
    exit 0
  fi
  ui_warn "LUKS" "no crypto volume detected"
  exit 1
}

ui_init
ui_header "Encryption Check"

case "$(dot_platform_id)" in
  macos) check_filevault ;;
  linux | wsl) check_luks ;;
  *)
    ui_err "Unsupported OS" "encryption check"
    exit 1
    ;;
esac
