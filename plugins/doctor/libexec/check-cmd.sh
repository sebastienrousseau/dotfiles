#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by the doctor's checks and repairs; inherits set -euo pipefail.
# Which commands a person can start, mise's among them.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_CHECK_CMD_LOADED:-0}" == "1" ]] && return 0
_DOT_CHECK_CMD_LOADED=1

## check_cmd — Test whether a command is invocable.
## Checks the process PATH first, then falls back to `mise ls --installed`
## so mise-managed tools (aqua:foo, npm:bar, plain foo) are recognised
## even when their shim hasn't been added to the current shell's PATH.
## mise is asked offline: what is installed is known here, and without a
## connection it would wait three seconds a question for the network.
## Args:  $1 — command name to look up.
## Exit:  0 if available, 1 otherwise. Silent on stdout/stderr.
check_cmd() {
  local cmd="$1"
  if command -v "$cmd" >/dev/null 2>&1; then
    return 0
  fi
  command -v mise >/dev/null 2>&1 || return 1
  _dot_mise_has "$cmd" && return 0
  # By the command's name, which is not always the tool's (rg, ripgrep).
  [[ -n "$_DOT_MISE_TOOLS" && -n "$(MISE_OFFLINE=1 mise which "$cmd" 2>/dev/null || true)" ]]
}

# _dot_mise_has NAME: whether mise has installed the tool NAME: the exact
# name, as `go` must not match `golangci-lint`; backends prefix it
# (aqua:owner/name, npm:name). A script that installs nothing sets
# _DOT_MISE_ONCE=1, and mise is asked for its list once. With no tool mise
# cannot have a command either, so check_cmd asks no more.
_DOT_MISE_TOOLS="" _DOT_MISE_ASKED=""
_dot_mise_has() {
  local name _
  if [[ -z "$_DOT_MISE_ASKED" ]]; then
    _DOT_MISE_ASKED="${_DOT_MISE_ONCE:-}"
    _DOT_MISE_TOOLS="$(MISE_OFFLINE=1 mise ls --installed 2>/dev/null || true)"
  fi
  while read -r name _; do
    [[ "$name" != "$1" && "${name##*[:/]}" != "$1" ]] || return 0
  done <<<"$_DOT_MISE_TOOLS"
  return 1
}
