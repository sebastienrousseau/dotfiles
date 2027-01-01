#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by ai.sh after ai-commands.sh: `dot ai check`, the health of the agents here or
# on a fleet host. Requires ui_*/has_command (utils.sh), the roster and the
# sandbox to be loaded by the caller.

# Re-source guard.
[[ "${_DOT_LIB_AI_DOCTOR_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_AI_DOCTOR_LOADED=1

# shellcheck source=../../../../lib/dot/parts.sh
source "${DOT_SDK:-$_AI_COMMANDS_DIR/../../../../lib/dot}/parts.sh"
_AI_DOCTOR_DIR="${BASH_SOURCE[0]%/*}"
# shellcheck source=ai-probe.sh
source "$_AI_DOCTOR_DIR/ai-probe.sh" # _ai_probe_version

# cmd_ai_doctor [--on <host>] — health-check the roster + gateway in one
# place, or run the check on a fleet host.
cmd_ai_doctor() {
  if [[ "${1:-}" == --on ]]; then
    ai_check_on "${2:-}"
    return
  fi
  _ai_doctor_report
}

# _ai_doctor_claude — the claude CLI's row; sets _ai_doctor_report's claude.
_ai_doctor_claude() {
  local version
  if ! has_command claude; then
    claude=warn
    ui_warn "claude CLI" "not installed (the gateway engine needs it)"
  elif version="$(_ai_probe_version claude)" && [[ -n "$version" ]]; then
    ui_ok "claude CLI" "${version%%$'\n'*}"
  else
    claude=unknown
    ui_err "claude CLI" "installed, but claude --version gives no answer"
  fi
}

# _ai_doctor_report — the local health report; takes no arguments. False when
# a part of it failed or gave no answer.
_ai_doctor_report() {
  local claude=ok sandbox=ok
  ui_header "AI doctor"
  _ai_doctor_claude
  if has_command dot-ai-serve; then
    ui_ok "gateway engine" "dot-ai-serve deployed"
  else
    ui_warn "gateway engine" "dot-ai-serve $(dot_program_hint dot-ai-serve)"
  fi
  has_command dot-ai-proxy && dot-ai-proxy status
  ui_section "Prerequisites"
  ai_prereq_rows
  _ai_doctor_sandbox
  local installed=0 total=0 eco_installed=0 b
  for b in "${AI_ROSTER_BINS[@]}"; do
    total=$((total + 1))
    has_command "$b" && installed=$((installed + 1))
  done
  ui_info "Roster" "$installed/$total tools installed — 'dot ai list' to see them"
  for b in "${AI_ROSTER_ECO_BINS[@]}"; do
    has_command "$b" && eco_installed=$((eco_installed + 1))
  done
  local eco_list="${AI_ROSTER_ECO_BINS[*]}"
  ui_info "Ecosystem" "$eco_installed/${#AI_ROSTER_ECO_BINS[@]} suite tools (${eco_list// /, }) — 'dot ai install NAME' adds one"
  dot_parts_ok "$claude" "$sandbox"
}

# _ai_doctor_sandbox: whether an agent could start: dot starts none when the
# sandbox does not work, unless told to do without. Sets sandbox.
_ai_doctor_sandbox() {
  local dir why
  if [[ "$(dot_sandbox_setting 2>/dev/null)" == off ]]; then
    sandbox=warn
    ui_warn "Sandbox" "turned off: agents can write and read what you can"
    return
  fi
  dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-sandbox-try.XXXXXX")"
  if why="$(dot_sandbox_prepare true "$dir" 2>&1)"; then
    ui_ok "Sandbox" "works here"
  else
    sandbox=fail
    # The last line before the refusal: what to do, or else what went wrong.
    ui_err "Sandbox" "agents do not start: $(sed 's/^dot sandbox: //; /^not started: /d' <<<"$why" | tail -n 1)"
  fi
  rmdir "$dir"
}
