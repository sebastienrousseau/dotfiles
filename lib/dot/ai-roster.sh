#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by the ai plugin (through $DOT_SDK: it is part of the plugin SDK),
# scripts/diagnostics/doctor.sh and scripts/ops/ai-setup.sh.
# Lookups over the AI roster. The data (lib/dot/data/ai-roster.sh) is
# generated from plugins/ai/roster.toml by tools/docs/gen_roster.py; no AI
# tool list is written by hand anywhere else.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_AI_ROSTER_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_AI_ROSTER_LOADED=1

# shellcheck source=data/ai-roster.sh disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/data/ai-roster.sh"

# _ai_roster_get <table> <key>: the value after "<key>=" in a generated
# table; 1 when the key is absent, or empty.
_ai_roster_get() {
  local line
  [[ -n "$2" ]] || return 1
  while IFS= read -r line; do
    if [[ "${line%%=*}" == "$2" ]]; then
      printf '%s\n' "${line#*=}"
      return 0
    fi
  done <<<"$1"
  return 1
}

# ai_roster_bin <name|alias>: the tool's binary; 1 for a name not in the roster.
ai_roster_bin() { _ai_roster_get "$AI_ROSTER_BIN_OF" "$1"; }

# ai_roster_package <binary>: its mise package; 1 when it has none.
ai_roster_package() { _ai_roster_get "$AI_ROSTER_PACKAGE_OF" "$1"; }

# ai_roster_native <binary>: its native installer function; 1 when it has none.
ai_roster_native() { _ai_roster_get "$AI_ROSTER_NATIVE_OF" "$1"; }

# ai_roster_login <binary>: the command `dot ai login` runs for it; 1 when
# it has none (signing in happens on first use).
ai_roster_login() { _ai_roster_get "$AI_ROSTER_LOGIN_OF" "$1"; }

# ai_roster_list <STATE|PROTECT|SIGN_IN|KEYS> <binary>: that list for the
# sandbox (agent-sandbox.sh), one item per line; nothing when it has none.
ai_roster_list() {
  local table="AI_ROSTER_$1_OF" items
  items="$(_ai_roster_get "${!table}" "$2")" || return 0
  printf '%s\n' "${items//:/$'\n'}"
}
