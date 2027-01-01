#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by the scripts of dot security <setting> apply; inherits set -euo
# pipefail. A command that ran is no setting that holds: what is said to be
# set was read back. proofs/Dotfiles/Protect.lean says what may be said.

[[ "${_DOT_SECURITY_CONFIRM_LOADED:-0}" == "1" ]] && return 0
_DOT_SECURITY_CONFIRM_LOADED=1

# shellcheck source=settings.sh
_CONFIRM_DIR="${BASH_SOURCE[0]%/*}"
source "$_CONFIRM_DIR/settings.sh"

SECURITY_DRY_RUN=0
SECURITY_FAILED=0

# security_begin TITLE LABEL VARIABLE VALUE [WORD...]: the header, and whether
# to go on: a dry run may, and else VARIABLE, which is VALUE, has to be 1.
security_begin() {
  local title="$1" label="$2" variable="$3" value="$4" word
  shift 4
  for word in "$@"; do
    case "$word" in --dry-run | -n) SECURITY_DRY_RUN=1 ;; esac
  done
  ui_init
  ui_header "$title"
  if ((SECURITY_DRY_RUN)); then
    ui_info "Mode" "dry-run (no changes will be made)"
  elif [[ "$value" != 1 ]]; then
    ui_warn "$label" "disabled by default"
    ui_info "Re-run" "$variable=1"
    exit 1
  fi
}

# security_run COMMAND...: run it, or only show it in a dry run.
security_run() {
  if ((SECURITY_DRY_RUN)); then ui_info "[dry-run]" "$*"; else "$@"; fi
}

# security_try COMMAND...: the same, and go on when it fails: security_confirm
# is told.
security_try() {
  security_run "$@" || SECURITY_FAILED=1
}

# security_confirm NAME: read NAME back and say what holds now; 1 when it is
# off, or when it cannot be read and a command had failed.
security_confirm() {
  ((SECURITY_DRY_RUN == 0)) || return 0
  security_read "$1"
  case "$SEC_STATUS:$SECURITY_FAILED" in
    pass:*) ui_ok "Set" "$SEC_DETAIL" ;;
    unknown:0) ui_warn "Not confirmed" "$SEC_DETAIL" ;;
    unknown:*)
      ui_err "Not set" "a command failed, and it could not be read back: $SEC_DETAIL"
      return 1
      ;;
    *)
      ui_err "Not set" "$SEC_DETAIL"
      return 1
      ;;
  esac
}

# security_need COMMAND...: run it; nothing goes on without it.
security_need() {
  security_run "$@" || {
    ui_err "Not set" "stopped at '$*', which failed"
    exit 1
  }
}
