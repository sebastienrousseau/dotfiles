#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/agent/libexec/agent.sh; inherits set -euo pipefail.
# dot agent card: show the agent card, and check the A2A one.

# dot agent card show [--a2a] [--json]
_agent_mode_card() {
  local card_file json_mode=0
  case " $* " in
    *" --a2a "*)
      _agent_mode_a2a_card "$@"
      return
      ;;
  esac
  card_file="$(_agent_card_file)"
  [[ -f "$card_file" ]] || die "Agent card not found: $card_file"
  if [[ "${1:-}" == "--json" || "${1:-}" == "-j" ]]; then
    json_mode=1
  fi
  dot_agent_session_log "card" "$(_agent_current_profile)" "ok"
  if [[ "$json_mode" -eq 1 ]] || ! command -v jq >/dev/null 2>&1; then
    exec cat "$card_file"
  fi
  ui_header "Agent Card"
  jq -r '
        "Name\t\(.name)",
        "Version\t\(.version)",
        "Protocols\t\(.protocols | join(", "))",
        "Default mode\t\(.defaultProfile)",
        "Support\t\(.platforms | join(", "))"
      ' "$card_file" | while IFS=$'\t' read -r key value; do
    ui_ok "$key" "$value"
  done
}

# _agent_a2a_expect <card> <label> <jq test> <jq ok-value> <error>: one
# validation line; returns 1 when the test fails.
_agent_a2a_expect() {
  local card="$1" label="$2" test="$3" ok="$4" err="$5"
  if jq -e "$test" "$card" >/dev/null 2>&1; then
    ui_ok "$label" "$(jq -r "$ok" "$card")"
  else
    ui_err "$label" "$err"
    return 1
  fi
}

# _agent_a2a_validate <card>: check an A2A v0.3 card; returns 1 on any issue.
_agent_a2a_validate() {
  local card="$1" issues=0 sv
  jq empty "$card" >/dev/null 2>&1 || {
    ui_err "JSON" "invalid"
    exit 1
  }
  ui_header "A2A v0.3 Card Validation"
  sv="$(jq -r '.specVersion // empty' "$card")"
  if [[ "$sv" == "0.3" ]]; then
    ui_ok "specVersion" "$sv"
  else
    ui_err "specVersion" "expected 0.3, got $sv"
    issues=$((issues + 1))
  fi
  _agent_a2a_expect "$card" skills '.skills | type == "array" and length > 0' '"\(.skills | length) skills"' "missing or empty" || issues=$((issues + 1))
  _agent_a2a_expect "$card" authentication '.authentication' '"present"' "missing" || issues=$((issues + 1))
  _agent_a2a_expect "$card" signing '.signing.method' '.signing.method' "missing method" || issues=$((issues + 1))
  [[ "$issues" -eq 0 ]]
}

# dot agent card show --a2a, and its old name dot agent a2a-card
_agent_mode_a2a_card() {
  local a2a_card_file json_mode=0 validate_mode=0 strict_mode=0
  local repo_root
  # `.well-known/` is NOT chezmoi-tracked — it lives at the
  # actual repo root, not the descended `defaults/` subdir.
  # Bypass `_agent_repo_root` (which descends) and read the
  # true root directly.
  repo_root="$(require_source_dir)"
  a2a_card_file="$repo_root/.well-known/agent-card.json"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json | -j)
        json_mode=1
        shift
        ;;
      --validate | --strict | -s)
        validate_mode=1
        strict_mode=1
        shift
        ;;
      *) shift ;;
    esac
  done
  [[ -f "$a2a_card_file" ]] || die "A2A v0.3 card not found: $a2a_card_file"
  dot_agent_session_log "a2a-card" "$(_agent_current_profile)" "ok"
  if [[ "$json_mode" -eq 1 ]]; then
    exec cat "$a2a_card_file"
  fi
  if [[ "$validate_mode" -eq 1 ]]; then
    _agent_a2a_validate "$a2a_card_file" || [[ "$strict_mode" -ne 1 ]] || exit 1
    return 0
  fi
  ui_header "A2A v0.3 Agent Card"
  jq -r '
        "Name\t\(.name)",
        "Version\t\(.version)",
        "Spec\t\(.specVersion)",
        "Protocols\t\(.protocols | join(", "))",
        "Skills\t\(.skills | length) defined",
        "Auth\t\(.authentication.schemes | join(", "))",
        "Signing\t\(.signing.method)"
      ' "$a2a_card_file" | while IFS=$'\t' read -r key value; do
    ui_ok "$key" "$value"
  done
}
