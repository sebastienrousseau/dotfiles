#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# =============================================================================
# heal-chezmoi.sh — Chezmoi drift and backup repair functions for heal.sh
# Sourced by heal.sh; inherits set -euo pipefail, ui.sh, and shared variables.
# =============================================================================

# create_pre_heal_backup: what the repairs outside chezmoi may touch. The
# re-apply below saves the files it changes itself.
create_pre_heal_backup() {
  log_info "Creating backup before heal..."
  bash "$REPO_ROOT/plugins/doctor/libexec/rollback.sh" backup pre_heal
}

_report_chezmoi_apply_result() {
  local applicable="$1" remaining
  remaining=$(chezmoi status 2>/dev/null | awk 'substr($0,2,1)!=" "' | wc -l | tr -d ' ')
  if [[ "$remaining" -eq 0 ]]; then
    ui_ok "chezmoi re-apply" "$applicable file(s) synced"
  else
    ui_warn "chezmoi re-apply" "$((applicable - remaining)) applied, $remaining still differ; see them with 'dot config diff'"
  fi
}

heal_chezmoi_drift() {
  if ! command -v chezmoi >/dev/null 2>&1; then return 0; fi

  local status_output
  if ! status_output=$(chezmoi status 2>/dev/null); then
    ISSUES_FOUND=$((ISSUES_FOUND + 1))
    ui_warn "chezmoi state" "unknown: chezmoi could not compare the files; run 'dot config status' for the reason"
    return 1
  fi

  if [[ -z "$status_output" ]]; then
    ui_ok "chezmoi state"
    return 0
  fi

  # Partition the drift: column 2 is what `chezmoi apply` would fix
  # (destination differs from source). Column 1 is source-only drift
  # (unstaged edits in the chezmoi source tree). Apply can't help with
  # the second case — that needs `git commit` in the source repo.
  local applicable
  local source_only
  applicable=$(printf '%s\n' "$status_output" | awk 'substr($0,2,1)!=" "' | wc -l | tr -d ' ')
  source_only=$(printf '%s\n' "$status_output" | awk 'substr($0,1,1)!=" " && substr($0,2,1)==" "' | wc -l | tr -d ' ')

  ISSUES_FOUND=$((ISSUES_FOUND + 1))

  # Skip the apply if every file is source-only drift; nothing to fix.
  if [[ "$applicable" -eq 0 ]]; then
    ui_warn "chezmoi state" "$source_only file(s) changed in the source only; commit or revert them there"
    return 0
  fi

  if [[ "$DRY_RUN" == "1" ]]; then
    log_dry "run 'chezmoi apply --force' to re-sync ($applicable file(s))"
    return 0
  fi

  # Capture apply output so we can surface failure reasons.
  local apply_log
  apply_log=$(mktemp)
  if chezmoi apply --force >"$apply_log" 2>&1; then
    FIXES_APPLIED=$((FIXES_APPLIED + 1))
    CHEZMOI_APPLIED=1
    persist_log "HEAL: chezmoi apply --force"
    _report_chezmoi_apply_result "$applicable"
  else
    ui_fail "chezmoi re-apply" "failed; see $apply_log"
    tail -5 "$apply_log" | sed 's/^/      /'
    return 1
  fi
  rm -f "$apply_log"
}
