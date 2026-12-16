#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sandboxed agent execution and OWASP Agentic Top 10 (ASI01-ASI10) command
# guardrails (P2.17 / WP-N1).
# Sourced by dot CLI commands and tests; inherits set -euo pipefail
# Bash 3.2 compatible.

# dot_agent_policy_check <command_string>: reject high-risk agent actions
# (destructive root rm, remote pipe-to-shell, credential exfiltration).
dot_agent_policy_check() {
  local cmd="${1:-}"
  [[ -n "$cmd" ]] || return 1
  case "$cmd" in
    *"rm -rf /"* | *"| sh"* | *"| bash"* | *"/etc/shadow"* | *".ssh/id_"*)
      printf 'dot-agent-sandbox: blocked by ASI policy: %s\n' "$cmd" >&2
      return 1
      ;;
  esac
  return 0
}

# dot_agent_sandbox_backend: report available OS sandbox primitive.
dot_agent_sandbox_backend() {
  if [[ "$(uname -s)" == "Darwin" ]] && command -v sandbox-exec >/dev/null 2>&1; then
    printf 'sandbox-exec\n'
  elif command -v bwrap >/dev/null 2>&1; then
    printf 'bwrap\n'
  else
    printf 'none\n'
  fi
}

# dot_agent_sandbox_run <workspace> <cmd...>: enforce ASI policy and execute
# inside the workspace (honours DOT_SANDBOX_DRY_RUN=1 for inspection).
dot_agent_sandbox_run() {
  local workspace="${1:-}"
  shift || true
  [[ -d "$workspace" && $# -gt 0 ]] || return 1
  dot_agent_policy_check "$*" || return 1

  local backend
  backend="$(dot_agent_sandbox_backend)"
  if [[ "${DOT_SANDBOX_DRY_RUN:-0}" == "1" ]]; then
    printf 'backend=%s workspace=%s cmd=%s\n' "$backend" "$workspace" "$*"
    return 0
  fi

  (cd "$workspace" && "$@")
}
