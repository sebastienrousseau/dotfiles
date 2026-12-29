#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles CLI - MCP Commands (moved from meta.sh, P2.1)
# mcp [doctor|registry|serve]; plugins/mcp/dot-mcp maps the ADR-020
# spellings onto these.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"

# _mcp_registry [--json]: the MCP servers this checkout knows, as a list, or
# the registry file itself with --json or without jq.
_mcp_registry() {
  local repo_root registry_file name transport launcher target
  repo_root="$(resolve_chezmoi_source_dir)"
  [[ -n "$repo_root" ]] || repo_root="$(require_source_dir)"
  registry_file="${MCP_REGISTRY_CONFIG:-$repo_root/dot_config/dotfiles/mcp-registry.json}"
  [[ "${1:-}" != "registry" ]] || shift
  if [[ ! -f "$registry_file" ]]; then
    die "MCP registry not found: $registry_file"
  fi
  if [[ "${1:-}" == "--json" || "${1:-}" == "-j" ]] || ! command -v jq >/dev/null 2>&1; then
    exec cat "$registry_file"
  fi
  ui_header "MCP Registry"
  jq -r '
    .servers
    | to_entries[]
    | "\(.key)\t\(if .value.enabled == false then "off" else "on" end)\t\(.value.transport)\(.value.launcher // "" | if . == "" then . else " via " + sub("^\\$\\{HOME\\}"; "~") end)\t\(.value.package // .value.url // "local")"
  ' "$registry_file" | while IFS=$'\t' read -r name state transport target; do
    if [[ "$state" == off ]]; then
      ui_info "$name" "off, $transport -> $target"
    else
      ui_ok "$name" "$transport -> $target"
    fi
  done
}

cmd_mcp() {
  local subcommand="doctor"
  case "${1:-}" in
    "" | -*) ;;
    *)
      subcommand="$1"
      shift
      ;;
  esac
  case "$subcommand" in
    doctor)
      [[ "${1:-}" != "doctor" ]] || shift
      run_script "scripts/diagnostics/mcp-doctor.sh" "MCP doctor script" "$@"
      ;;
    registry) _mcp_registry "$@" ;;
    serve) cmd_mcp_serve "$@" ;;
    *)
      echo "Usage: dot mcp [doctor|registry|serve]" >&2
      exit 1
      ;;
  esac
}

# _mcp_dot_bin ROOT: the dot on PATH when it is a script, else ROOT/bin/dot.
_mcp_dot_bin() {
  local dot
  dot="$(command -v dot 2>/dev/null || true)"
  [[ -n "$dot" && "$(head -c 2 "$dot" 2>/dev/null)" == '#!' ]] || dot="$1/bin/dot"
  printf '%s\n' "$dot"
}

# cmd_mcp_serve — exec the stdio MCP server (dot-mcp).
#
# This is the transport `.well-known/mcp/server-card.json` advertises:
# JSON-RPC 2.0 over newline-delimited frames on stdin/stdout. Nothing this
# function prints may reach stdout, because stdout is the protocol stream from
# the moment the client launches us — every message below goes to stderr, and
# the server is exec'd so it owns the descriptors outright.
#
# The binary is deployed by run_onchange_26-build-dot-mcp.sh. When it is not
# built yet and a Go toolchain is available, it is built on demand into the
# user cache rather than failing: a client that trusted the card must get a
# server, not an error.
cmd_mcp_serve() {
  local repo_root bin src cache
  # The server wants the checkout, not the chezmoi source inside it
  # (defaults/). Deriving it as the chezmoi source's parent named the
  # directory above the checkout when there was no .chezmoiroot.
  repo_root="$(require_source_dir)"

  # Tell the server which tree it is serving, and which CLI to shell out to,
  # so it never has to guess either. The dot on PATH counts only when it is
  # a script: Graphviz installs a binary named dot.
  export DOT_MCP_REPO_ROOT="$repo_root"
  export DOT_MCP_DOT_BIN="${DOT_MCP_DOT_BIN:-$(_mcp_dot_bin "$repo_root")}"

  if bin="$(command -v dot-mcp 2>/dev/null)"; then
    exec "$bin" serve "$@"
  fi
  if [[ -x "$HOME/.local/bin/dot-mcp" ]]; then
    exec "$HOME/.local/bin/dot-mcp" serve "$@"
  fi

  src="$repo_root/defaults/dot_local/share/dot-mcp"
  [[ -d "$src" ]] || src="$HOME/.local/share/dot-mcp"
  if [[ -f "$src/main.go" ]] && has_command go; then
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles"
    mkdir -p "$cache"
    echo "dot mcp serve: building dot-mcp (first run)…" >&2
    # shellcheck source=../../../lib/dot/install-go-helper.sh
    if (source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/install-go-helper.sh" && dot_go_path && cd "$src" && go build -ldflags "-X main.version=$(dotfiles_version)" -o "$cache/dot-mcp" .) >&2; then
      exec "$cache/dot-mcp" serve "$@"
    fi
  fi

  echo "dot mcp serve: dot-mcp is not built. Run 'chezmoi apply' (or 'go build' in $src) to install it." >&2
  exit 1
}

cmd_mcp "$@"
