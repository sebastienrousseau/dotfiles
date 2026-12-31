#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot security disk show`: is the disk under the system and the home folder
# encrypted (settings.sh reads it, as for `dot security status`).
# Exit codes: 0 encrypted, 1 not, 2 when it cannot be told.
set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=settings.sh
source "$SCRIPT_DIR/settings.sh"

ui_init
ui_header "Encryption Check"

case "$(dot_platform_id)" in
  macos | linux | wsl) security_read disk ;;
  *)
    ui_err "Unsupported OS" "encryption check"
    exit 1
    ;;
esac

case "$SEC_STATUS" in
  pass) ui_ok "Disk" "$SEC_DETAIL" ;;
  fail)
    ui_warn "Disk" "$SEC_DETAIL"
    exit 1
    ;;
  *)
    ui_warn "Disk" "cannot tell: $SEC_DETAIL"
    exit 2
    ;;
esac
