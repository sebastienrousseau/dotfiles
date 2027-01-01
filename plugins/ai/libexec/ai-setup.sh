#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot ai login [tool…]`: authenticate the installed AI tools, every roster
# tool or the ones named. The tools and their login commands come from the
# roster (plugins/ai/roster.toml, `login`); a tool that signs in on first use
# is checked with `<bin> --version`. Without a name it asks before each login.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ai-roster.sh"

# _boxed <bin>: whether it signs in inside the sandbox. It would keep its
# sign-in in the desktop's keyring otherwise, where its agent cannot read it.
_boxed() {
  local b
  for b in ${AI_ROSTER_LOGIN_BOXED[@]+"${AI_ROSTER_LOGIN_BOXED[@]}"}; do [[ "$b" != "$1" ]] || return 0; done
  return 1
}

# _run_login <bin> CMD...: the login, in an empty folder where it is boxed.
_run_login() {
  local bin="$1" empty rc=0
  shift
  if [[ "${2:-}" == --version ]] || ! _boxed "$bin"; then
    "$@"
    return
  fi
  empty="$(mktemp -d "${TMPDIR:-/tmp}/dot-login.XXXXXX")" || return 1
  bash "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/agent-sandbox.sh" --agent "$bin" --workspace "$empty" -- "$@" || rc=$?
  rm -rf "${empty:?}"
  return "$rc"
}

# _skips_login <title>: with no tool named, a no leaves this one out.
_skips_login() {
  local rc=0
  [[ ${#WANT[@]} -eq 0 ]] || return 1
  ui_confirm "Sign in to $1?" n || rc=$?
  ((rc == 1))
}

# setup_tool <title> <bin>: run the tool's login command, or its version
# probe; a login needs a terminal. False when the tool is not ready.
setup_tool() {
  local name="$1" bin="$2" login
  local -a argv
  login="$(ai_roster_login "$bin" || true)"
  read -ra argv <<<"${login:-$bin --version}"
  ui_section "Setting up $name"
  if ! command -v "$bin" >/dev/null 2>&1; then
    ui_err "$name" "Binary not found. Run 'dot ai install $bin' first."
    return 1
  fi
  if [[ -n "$login" && ! -t 0 ]]; then
    ui_info "$name" "non-interactive shell; skipping login. Run '$login' in a terminal."
    return 1
  fi
  if [[ -n "$login" ]] && _skips_login "$name"; then
    ui_info "$name" "left as it is"
    return 1
  fi
  ui_info "Tool found, initiating authentication..."
  if ! _run_login "$bin" "${argv[@]}"; then
    ui_warn "$name" "Setup/Auth skipped or failed."
    return 1
  fi
}

# _wanted <bin>: true when no tool was named, or this one was.
_wanted() {
  local w
  [[ ${#WANT[@]} -eq 0 ]] && return 0
  for w in "${WANT[@]}"; do [[ "$w" != "$1" ]] || return 0; done
  return 1
}

# _name_unlisted: the tools named that are not in seen count as not ready.
_name_unlisted() {
  local bin
  for bin in ${WANT[@]+"${WANT[@]}"}; do
    [[ "$seen" != *" $bin "* ]] || continue
    wanted=$((wanted + 1)) seen="$seen$bin "
    ui_err "$bin" "has no sign-in of its own; 'dot ai list' shows the tools that have one"
  done
}

WANT=()
for arg in "$@"; do
  bin="$(ai_roster_bin "$arg")" || {
    ui_err "dot ai login" "'$arg' is not a roster tool (dot ai list)"
    exit 2
  }
  WANT+=("$bin")
done

ready=0 wanted=0 seen=" "
ui_header "Universal AI Toolchain Setup"
for row in "${AI_ROSTER_STATUS[@]}"; do
  IFS='|' read -r _ _ title bin _ <<<"$row"
  _wanted "$bin" || continue
  wanted=$((wanted + 1)) seen="$seen$bin "
  if setup_tool "$title" "$bin"; then ready=$((ready + 1)); fi
done
_name_unlisted

ui_section "Summary"
if ((ready > 0)); then
  ui_ok "$ready of $wanted tools ready" "'dot ai status' lists them"
else
  ui_warn "No tool is ready" "'dot ai install' adds one"
fi
# A tool that was asked for by name must be ready.
[[ ${#WANT[@]} -eq 0 || "$ready" -eq "$wanted" ]]
