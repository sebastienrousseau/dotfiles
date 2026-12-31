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

# dot agent card show --a2a [--json]
_agent_mode_a2a_card() {
  local a2a_card_file repo_root
  # `.well-known/` is NOT chezmoi-tracked — it lives at the
  # actual repo root, not the descended `defaults/` subdir.
  # Bypass `_agent_repo_root` (which descends) and read the
  # true root directly.
  repo_root="$(require_source_dir)"
  a2a_card_file="$repo_root/.well-known/agent-card.json"
  [[ -f "$a2a_card_file" ]] || die "A2A v0.3 card not found: $a2a_card_file"
  dot_agent_session_log "a2a-card" "$(_agent_current_profile)" "ok"
  case " $* " in *" --json "* | *" -j "*) exec cat "$a2a_card_file" ;; esac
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
