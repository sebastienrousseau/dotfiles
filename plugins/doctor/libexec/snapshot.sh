#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Snapshot current system/tooling state
# Usage: dot doctor snapshot new [--baseline|-b] [--force|-f]

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/probe.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/probe.sh"
# shellcheck source=../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh" # _dot_json_str
# shellcheck source=../../../lib/dot/whole-file.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/whole-file.sh"

ui_init

# _snapshot_args <args…> — set BASELINE and FORCE; anything else is ignored.
_snapshot_args() {
  BASELINE=false
  FORCE=false
  local arg
  for arg in "$@"; do
    case "$arg" in
      --baseline | -b) BASELINE=true ;;
      --force | -f) FORCE=true ;;
    esac
  done
}
_snapshot_args "$@"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot/config/snapshots"
mkdir -p "$STATE_DIR"

if $BASELINE; then
  output="$STATE_DIR/baseline.json"
else
  output="$STATE_DIR/snapshot_$(date +%Y%m%d_%H%M%S).json"
fi

# first_line <command…> — the first line of a tool's output, or nothing if
# the tool is missing, fails or does not answer within 5 seconds (rustc's
# rustup proxy waits forever when HOME has no toolchain).
first_line() {
  dot_probe 5 "$@" | head -1 || true
}

version_of() {
  first_line "$1" --version | awk '{print $NF}'
}

dot_version=""
if [[ -f "$SCRIPT_DIR/../../../package.json" ]]; then
  dot_version=$(sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$SCRIPT_DIR/../../../package.json" | head -1)
fi

# _snapshot_field INDENT NAME VALUE [END]
_snapshot_field() {
  printf '%s"%s": %s%s\n' "$1" "$2" "$(_dot_json_str "$3")" "${4-,}"
}

# _snapshot_json: the snapshot. Its fields keep this order and one a line:
# `dot doctor snapshot list` reads them so.
_snapshot_json() {
  local now
  now="$(date -Iseconds)" || return 1
  printf '{\n'
  _snapshot_field "  " timestamp "$now"
  _snapshot_field "  " os "$(uname -s 2>/dev/null || echo unknown)"
  _snapshot_field "  " kernel "$(uname -r 2>/dev/null || echo unknown)"
  _snapshot_field "  " shell "$(basename "${SHELL:-}")"
  _snapshot_field "  " dotfiles_version "$dot_version"
  printf '  "tools": {\n'
  _snapshot_field "    " chezmoi "$(version_of chezmoi)"
  _snapshot_field "    " git "$(version_of git)"
  _snapshot_field "    " zsh "$(version_of zsh)"
  _snapshot_field "    " node "$(version_of node)"
  _snapshot_field "    " python "$(first_line python3 --version | awk '{print $2}')"
  _snapshot_field "    " rustc "$(first_line rustc --version | awk '{print $2}')"
  _snapshot_field "    " go "$(first_line go version | awk '{print $3}')"
  _snapshot_field "    " nvim "$(first_line nvim --version | awk '{print $2}')"
  _snapshot_field "    " tmux "$(first_line tmux -V | awk '{print $2}')"
  _snapshot_field "    " starship "$(version_of starship)"
  _snapshot_field "    " mise "$(version_of mise)" ""
  printf '  }\n}\n'
}

_snapshot_write() {
  if [[ "$FORCE" == true ]]; then
    dot_write_whole --replace "$output" _snapshot_json
  else
    dot_write_whole "$output" _snapshot_json
  fi
}

rc=0
_snapshot_write || rc=$?
case "$rc" in
  0)
    ui_dot_banner "Diagnostics"
    ui_ok "Snapshot" "$output"
    ;;
  2) ui_warn "Snapshot" "$output already exists (use --force)" ;;
  *)
    ui_err "Snapshot" "$output could not be written; nothing was changed"
    exit 1
    ;;
esac
