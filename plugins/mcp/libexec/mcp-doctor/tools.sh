#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by mcp-doctor.sh; inherits set -euo pipefail
# `dot mcp check --tools`: what each server tells the model, against the record
# of what was approved (plugins/mcp/libexec/mcp-tools.py). It starts dot's own
# server and those of the managed configuration, which Claude starts anyway.
# Servers of a project's .mcp.json are not started: nobody may have agreed to
# run them yet.

_mcp_check_tools() {
  local level server text rows
  _mcp_section "Tools"
  if ! command -v python3 >/dev/null 2>&1; then
    log_warn "Tools" "not compared: this needs python3"
    return 0
  fi
  set -- --record "$MCP_TOOLS_RECORD"
  [[ "$JSON_VALID" -ne 1 ]] || set -- "$@" --config "$MCP_CONFIG"
  rows="$(python3 "$SCRIPT_DIR/mcp-tools.py" check "$@" --server dot -- \
    "${BASH:-bash}" "$REPO_ROOT/bin/dot" mcp serve)" || true
  if [[ -z "$rows" ]]; then
    log_fail "Tools" "could not be compared"
    return 0
  fi
  while IFS=$'\t' read -r level server text; do
    case "$level" in
      ok) log_success "$server" "$text" ;;
      warn) log_warn "$server" "$text" ;;
      *) log_fail "$server" "$text" ;;
    esac
  done <<<"$rows"
}
