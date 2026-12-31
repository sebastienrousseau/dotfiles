#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/doctor/libexec/diagnose.sh: the toolchain sections of
# `dot doctor` (Core Shells, Modern CLI Tools, Infrastructure). They use the
# doctor's _ok/_warn/_fail/_section and its path helpers.
#
# install.sh deploys configs; the toolchain (packages, fonts, tools) comes
# only with `install.sh --provision`, which records each provisioning script
# it ran successfully (install/lib/provision.sh). A toolchain command that is
# missing is a failure once that has happened on this machine, and before it
# a warning that says how to provision: a configs-only install is not broken.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_DOCTOR_TOOLCHAIN_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_DOCTOR_TOOLCHAIN_LOADED=1

# shellcheck source=../../../../lib/dot/provision-state.sh disable=SC1091
source "${DOT_SDK:-${BASH_SOURCE[0]%/*}/../../../../lib/dot}/provision-state.sh"
# shellcheck source=../../../../lib/dot/source-tree.sh
source "${DOT_SDK:-${BASH_SOURCE[0]%/*}/../../../../lib/dot}/source-tree.sh"

# _toolchain_installing: whether install.sh --provision is still at work in
# the background: what is missing then is on its way. Asked once per doctor.
_toolchain_installing() {
  [[ -n "${_TOOLCHAIN_INSTALLING:-}" ]] || {
    _TOOLCHAIN_INSTALLING=no
    ! provision_running "$(provision_state_dir)" || _TOOLCHAIN_INSTALLING=yes
  }
  [[ "$_TOOLCHAIN_INSTALLING" == yes ]]
}

# _ready_made: whether the files in this account came with the system and no
# dotfiles are set up here. What such a system leaves out, it left out on
# purpose: that is worth a note, and no fault. Asked once per doctor.
_ready_made() {
  [[ -n "${_READY_MADE:-}" ]] || {
    _READY_MADE=no
    ! dot_home_without_source || _READY_MADE=yes
  }
  [[ "$_READY_MADE" == yes ]]
}

# _toolchain_tree: the dotfiles that are applied here, whose install.sh it is.
_toolchain_tree() {
  dot_applied_tree "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)" || printf '%s' "$HOME/.dotfiles"
}

# _doctor_setup: how the latest install.sh --provision is doing, or how it
# ended when it did not install everything.
_doctor_setup() {
  local state again installing=no left bad
  state="$(provision_state_dir)"
  [[ -r "$state/run" ]] || return 0
  again="retry with: bash $(pretty_path "$(_toolchain_tree)")/install.sh --provision"
  # In this order: what ends or fails in between is reported twice at most.
  ! _toolchain_installing || installing=yes
  left="$(provision_left "$state")"
  bad="$(provision_failed "$state")"
  if [[ "$installing" == yes ]]; then
    _warn "setup" "still installing in the background: $left${bad:+; failed so far: $bad} (log: $state/log)"
  elif [[ -n "$bad" ]]; then
    _fail "setup" "not installed: $bad (log: $state/log); $again"
  elif [[ ! -e "$state/result" ]]; then
    _fail "setup" "stopped before it installed: $left; $again"
  else
    _ok "setup" "everything was installed"
  fi
}

# _toolchain_provisioned: whether `install.sh --provision` has succeeded here,
# by the state run_provision keeps.
_toolchain_provisioned() {
  [[ -s "$(provision_state_dir)/hashes" ]]
}

# _doctor_chezmoi_state: whether the files are as the dotfiles would write them.
# --exclude=always: a run_before_/run_after_ script (the macOS iCloud hook)
# is "pending" on every apply by design, so plain `verify` exits 1 forever
# on a fully synchronised machine. Files, dirs, symlinks and run_once/
# run_onchange scripts still count.
# Some files name a tool once it is there (sccache in ~/.cargo/config.toml), so
# a setup that still installs tools makes them differ: no fault of the machine.
_doctor_chezmoi_state() {
  if _ready_made; then
    _ok "chezmoi state" "no dotfiles are set up in this account: nothing to compare"
  elif chezmoi verify --exclude=always &>/dev/null; then
    _ok "chezmoi state" "synchronized"
  elif _toolchain_installing; then
    _warn "chezmoi state" "differs while tools are being installed in the background; once that has ended, run: dot sync"
  else
    _fail "chezmoi state" "drifted (run dot doctor drift show)"
  fi
}

# _missing <cmd>: report a toolchain command that is not installed.
_missing() {
  if _toolchain_installing; then
    _warn "$1" "being installed in the background"
  elif _toolchain_provisioned; then
    _fail "$1" "missing"
  elif _ready_made; then
    _ok "$1" "not part of this system"
  else
    _warn "$1" "not installed (toolchain not provisioned: install.sh --provision)"
  fi
}

# --- Core Shells ---
_doctor_core_shells() {
  _section "Core Shells"
  _doctor_setup
  for cmd in zsh fish starship; do
    if check_cmd "$cmd"; then
      cmd_path="$(command_path "$cmd")"
      _ok "$cmd" "$(pretty_path "$cmd_path") ($(tool_source "$cmd_path"))"
    elif [[ "$cmd" == "fish" ]]; then
      _ok "$cmd" "optional (not installed)"
    else
      _missing "$cmd"
    fi
  done

  if check_cmd "nu"; then
    cmd_path="$(command_path "nu")"
    _ok "nu" "$(pretty_path "$cmd_path") ($(tool_source "$cmd_path"))"
  elif check_cmd "nushell"; then
    cmd_path="$(command_path "nushell")"
    _ok "nu" "$(pretty_path "$cmd_path") ($(tool_source "$cmd_path"))"
  else
    _ok "nu" "optional (not installed)"
  fi
}

# _doctor_mise_pins: the tools that mise's configuration pins and that did not
# install: `dot system update` can end without one of them.
_doctor_mise_pins() {
  local missing
  check_cmd mise && ! _toolchain_installing || return 0
  missing="$(dot_mise_missing)" || return 0 # no answer says nothing about the pins
  [[ -n "$missing" ]] || return 0
  if _toolchain_provisioned; then
    _fail "mise tools" "not installed: $missing. Install them: cd ~ && mise install"
  elif _ready_made; then
    _ok "mise tools" "not part of this system: $missing"
  else
    _warn "mise tools" "not installed: $missing (toolchain not provisioned: install.sh --provision)"
  fi
}

# --- Modern CLI Tools ---
# chezmoi is the one entry install.sh itself installs, so it is a failure
# whether or not the toolchain was provisioned.
_doctor_modern_cli_tools() {
  _section "Modern CLI Tools"
  for cmd in rg bat chezmoi fzf zoxide atuin yazi zellij; do
    if check_cmd "$cmd"; then
      _ok "$cmd" "$(pretty_path "$(command_path "$cmd")")"
    elif [[ "$cmd" == "bat" ]] && check_cmd "batcat"; then
      _ok "$cmd" "$(pretty_path "$(command_path "batcat")") (batcat)"
    elif [[ "$cmd" == "chezmoi" ]]; then
      _fail "$cmd" "missing"
    else
      _missing "$cmd"
    fi
  done
  _doctor_mise_pins
}

# --- Infrastructure ---
_doctor_infrastructure() {
  _section "Infrastructure"
  for cmd in pueue wasmtime nix sops age hyperfine; do
    if check_cmd "$cmd"; then
      _ok "$cmd" "$(pretty_path "$(command_path "$cmd")")"
    elif [[ "$cmd" == "nix" ]]; then
      _ok "$cmd" "optional (not installed)"
    else
      _missing "$cmd"
    fi
  done

  if check_cmd pueue; then
    if "$(command_path pueue)" status >/dev/null 2>&1; then
      _ok "pueue daemon" "running"
    else
      _ok "pueue daemon" "not running; silent-run starts it"
    fi
  fi
}
