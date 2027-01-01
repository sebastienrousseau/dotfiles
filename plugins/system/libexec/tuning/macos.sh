#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# macOS tuning (opt-in)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/ui.sh"
# shellcheck source=settings.sh
source "$SCRIPT_DIR/settings.sh"

ui_init
ui_header "macOS Tuning"

if [[ "${DOTFILES_TUNING:-0}" != "1" ]]; then
  ui_warn "Tuning" "disabled. Re-run with DOTFILES_TUNING=1"
  exit 0
fi

if [[ "${DOTFILES_PROFILE:-}" != "laptop" && "${DOTFILES_PROFILE:-}" != "desktop" && "${DOTFILES_PROFILE:-}" != "server" ]]; then
  ui_err "DOTFILES_PROFILE" "not set to known profile"
  exit 1
fi

ui_info "Applying" "macOS tuning"

# restart PROGRAM: it reads its settings when it starts.
restart() { [[ -z "$1" ]] || killall "$1" >/dev/null 2>&1 || true; }

# The key repeat needs a new login to apply fully.
last=""
FAILED=()
while IFS='|' read -r program domain key type value <&3; do
  [[ "$program" == "$last" ]] || restart "$last"
  last="$program"
  defaults write "$domain" "$key" "-$type" "$value" || FAILED+=("$domain $key")
done 3< <(tuning_macos)
restart "$last"

if ((${#FAILED[@]} > 0)); then
  ui_err "macOS tuning" "${#FAILED[@]} not set: ${FAILED[*]}"
  exit 1
fi
ui_ok "macOS tuning" "complete"
