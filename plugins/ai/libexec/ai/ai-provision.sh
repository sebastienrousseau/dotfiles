#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# One consented path from "an AI tool is missing" to "it is installed", shared
# by `dot ai install`, the `dot ai` status offer, and `dot ai <tool>`.
# Sourced by ai-commands.sh after utils.sh (for preflight.sh); inherits
# set -euo pipefail.
#
# A tool installs one of two ways: a native installer (checksum-pinned, needs
# curl) or mise. mise is itself offered, with consent, when a tool needs it.
# A native installer worked when it did not fail and the tool's command exists
# afterwards (proofs/Dotfiles/AiTools.lean).
#
# Bash 3.2 compatible (macOS /bin/bash): no associative arrays, no namerefs.

[[ -n "${_DOT_AI_PROVISION_LOADED:-}" ]] && return 0
_DOT_AI_PROVISION_LOADED=1

_AI_PROVISION_DIR="${BASH_SOURCE[0]%/*}"
[[ "$_AI_PROVISION_DIR" == /* ]] || _AI_PROVISION_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=ai-install.sh disable=SC1091
source "$_AI_PROVISION_DIR/ai-install.sh"
# shellcheck source=ai-update.sh disable=SC1091
source "$_AI_PROVISION_DIR/ai-update.sh"

# ai_install_method <bin>: native:<function> or mise:<package>; 1 (and no
# output) when nothing can install it.
ai_install_method() {
  local found
  if found="$(ai_roster_native "$1")"; then
    printf 'native:%s' "$found"
    return 0
  fi
  found="$(_ai_mise_pkg "$1")"
  [[ -n "$found" ]] || return 1
  printf 'mise:%s' "$found"
}

# _ai_tool_present <bin>: on PATH, or in the directories the native
# installers write to (a fresh install is not on this shell's PATH yet).
_ai_tool_present() {
  local dir
  hash -r 2>/dev/null || true
  command -v "$1" >/dev/null 2>&1 && return 0
  for dir in "$HOME/.local/bin" "$HOME/.kimi-code/bin" "$HOME/.amp/bin" "$HOME/.grok/bin"; do
    [[ -x "$dir/$1" ]] && return 0
  done
  return 1
}

# _ai_tool_dangling <bin>: 0 when a dangling symlink for <bin> sits in a native
# installer directory (e.g. a pruned bundle target under ~/.local/share), so
# `dot ai update` repairs it rather than skipping it as uninstalled.
_ai_tool_dangling() {
  local dir
  for dir in "$HOME/.local/bin" "$HOME/.kimi-code/bin" "$HOME/.amp/bin" "$HOME/.grok/bin"; do
    [[ -L "$dir/$1" && ! -e "$dir/$1" ]] && return 0
  done
  return 1
}

# ai_why_missing <bin> <tool>: why it cannot start, and the command that helps.
# On macOS a cleaner took the program of Claude Code away, and left its link.
ai_why_missing() {
  if _ai_tool_dangling "$1"; then
    printf 'its program is gone, an update or a cleaner removed it; to repair it: dot ai install %s\n' "$2"
  else
    printf 'not installed: dot ai install %s\n' "$2"
  fi
}

# _ai_drop_dead_link <bin>: a link to nothing goes before the vendor's
# installer, which cannot write its program through it.
_ai_drop_dead_link() {
  local dir
  for dir in "$HOME/.local/bin" "$HOME/.kimi-code/bin" "$HOME/.amp/bin" "$HOME/.grok/bin"; do
    [[ ! -L "$dir/$1" || -e "$dir/$1" ]] || rm -f "${dir:?}/$1"
  done
}

# ai_prepare <bin>...: the prerequisites these tools need, offered with
# consent before anything installs: mise for mise-installed tools, and curl
# for native installers. Returns 1 when no route to install any of them is
# left (the caller then stops instead of reporting each tool as failed).
ai_prepare() {
  local bin need_mise=0 need_curl=0 routes=0
  for bin in "$@"; do
    case "$(ai_install_method "$bin" || true)" in
      mise:*) need_mise=1 ;;
      native:*) need_curl=1 ;;
    esac
  done
  if [[ "$need_curl" == 1 ]]; then
    if command -v curl >/dev/null 2>&1; then
      routes=1
    else
      ui_warn "curl" "not installed — native installers (claude, goose, …) need it"
    fi
  fi
  if [[ "$need_mise" == 1 ]] && dot_ensure_mise "these AI tools install through it"; then
    routes=1
  fi
  [[ "$routes" == 1 || "$need_mise$need_curl" == 00 ]]
}

# _ai_conf_d_version <package>: the version the dotfiles pin, in mise's conf.d.
_ai_conf_d_version() { _ai_version_in "$(_ai_mise_dir)/conf.d/00-dotfiles.toml" "$1"; }

# _ai_quietly <label> <command...>: run it behind one line. When it fails, the
# last of what it said is shown.
_ai_quietly() {
  local log rc=0 label="$1"
  shift
  log="$(mktemp "${TMPDIR:-/tmp}/dot-ai-log.XXXXXX")" || return 1
  ui_spinner_start "$label"
  "$@" >"$log" 2>&1 || rc=$?
  ui_spinner_stop
  [[ "$rc" == 0 ]] || tail -n 8 "$log" | sed 's/^/    /' >&2
  rm -f "$log"
  return "$rc"
}

# _ai_mise_install <package[options]@version>: a tool conf.d already
# declares at this version is installed with `mise install`, and then a global
# pin of it is dropped: it outranks conf.d and would freeze the tool. A tool
# conf.d does not declare, or declares at another version, needs `mise use -g`
# to be activated at all.
_ai_mise_install() {
  local pkg="${1%@*}" version="${1##*@}" key
  key="${pkg%%\[*}"
  if [[ "$(_ai_conf_d_version "$key")" == "$version" ]]; then
    _ai_quietly "Installing $key $version" _ai_in_scratch_dir mise install "$1" || return 1
    _ai_drop_global_pin "$key"
  else
    _ai_quietly "Installing $key $version" _ai_in_scratch_dir mise use -g "$1"
  fi
}

# _ai_native_install <function> <label>: run a native installer with limits on
# its curl, given through curl's config file: a server that never answered
# held a whole setup for two minutes. The user's own settings (a proxy) are
# read too, and win. 1 when the installer failed.
_ai_native_install() {
  local dir own
  dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-ai-curl.XXXXXX")" || return
  printf '%s\n' "connect-timeout = 10" "speed-limit = 1000" "speed-time = 20" "retry = 2" >"$dir/.curlrc"
  for own in "${CURL_HOME:-$HOME}/.curlrc" "${XDG_CONFIG_HOME:-$HOME/.config}/curlrc" "$HOME/.curlrc"; do
    [[ -r "$own" ]] || continue
    cat "$own" >>"$dir/.curlrc"
    break
  done
  _AI_NATIVE_FAILED=0
  CURL_HOME="$dir" "$1" "$2" || _AI_NATIVE_FAILED=1
  rm -rf "$dir"
  [[ "$_AI_NATIVE_FAILED" == 0 ]]
}

# ai_install_tool <bin> [label]: install one tool. 0 installed, 1 failed,
# 2 no installer (or its prerequisite is missing).
ai_install_tool() {
  local bin="$1" label="${2:-$1}" method spec
  method="$(ai_install_method "$bin")" || return 2
  case "$method" in
    native:*)
      command -v curl >/dev/null 2>&1 || return 2
      _ai_drop_dead_link "$bin"
      _ai_native_install "${method#native:}" "$label" && _ai_tool_present "$bin"
      ;;
    mise:*)
      command -v mise >/dev/null 2>&1 || return 2
      _ai_pins_load
      spec="$(ai_pinned_spec "${method#mise:}")" || return 1
      ui_info "Installing" "$label via mise ($spec)"
      # mise's own status is reliable; the new shim may not be on this
      # shell's PATH yet, so a presence check would misreport success.
      _ai_mise_install "$spec"
      ;;
    *) return 2 ;;
  esac
}

# ai_install_report <bin> <label> <status>: one line per tool's outcome.
ai_install_report() {
  case "$3" in
    0) ui_ok "$2" "installed" ;;
    2) ui_warn "$2" "skipped — no installer or prerequisite here" ;;
    *) ui_err "$2" "install failed" ;;
  esac
}

# ai_prereq_rows: prerequisite health for `dot ai check`.
ai_prereq_rows() {
  _ai_prereq_row mise "installs most AI tools" "dot system update --yes (or dot ai install --yes)"
  _ai_prereq_row node "npm-based tools (codex, copilot, qwen, …)" "mise install node"
  _ai_prereq_row uv "Python tools (aider)" "mise install uv"
  _ai_prereq_row curl "native installers (claude, goose, …)" "your system package manager"
  _ai_prereq_row cargo "builds the dot ai screen where the release has none" "install Rust from https://rustup.rs"
}

_ai_prereq_row() {
  if command -v "$1" >/dev/null 2>&1; then
    ui_ok "$1" "$2"
  else
    ui_warn "$1" "missing — $2; install: $3"
  fi
}
