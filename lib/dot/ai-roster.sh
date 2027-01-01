#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by the ai plugin (through $DOT_SDK: it is part of the plugin SDK),
# plugins/doctor/libexec/diagnose.sh and plugins/ai/libexec/ai-setup.sh.
# Lookups over the AI roster. The data (lib/dot/data/ai-roster.sh) is
# generated from plugins/ai/roster.toml by tools/docs/gen_roster.py; no AI
# tool list is written by hand anywhere else.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_AI_ROSTER_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_AI_ROSTER_LOADED=1

# shellcheck source=data/ai-roster.sh disable=SC1091
source "${BASH_SOURCE[0]%/*}/data/ai-roster.sh"

# _ai_roster_get <table> <key>: the value after "<key>=" in a generated
# table; 1 when the key is absent, or empty.
_ai_roster_get() {
  local REPLY
  _ai_roster_find "$1" "$2" && printf '%s\n' "$REPLY"
}

# _ai_roster_find <table> <key>: the same in REPLY, without a process.
_ai_roster_find() {
  local table=$'\n'"$1"
  [[ -n "$2" && "$table" == *$'\n'"$2="* ]] || return 1
  REPLY="${table#*$'\n'"$2="}"
  REPLY="${REPLY%%$'\n'*}"
}

# ai_roster_bin <name|alias>: the tool's binary; 1 for a name not in the roster.
ai_roster_bin() { _ai_roster_get "$AI_ROSTER_BIN_OF" "$1"; }

# ai_roster_code <binary>: the three capitals its sessions begin with.
ai_roster_code() { _ai_roster_get "$AI_ROSTER_CODE_OF" "$1"; }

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
  local REPLY
  ! ai_roster_items "$1" "$2" || printf '%s\n' "$REPLY"
}

# ai_roster_items <table> <binary>: ai_roster_list in REPLY, without a
# process; 1 when there is none.
ai_roster_items() {
  local table="AI_ROSTER_$1_OF"
  _ai_roster_find "${!table}" "$2" && REPLY="${REPLY//:/$'\n'}"
}

# ai_nearest <word> <words>: the one of <words> that <word> was most likely
# meant to be: one letter off, or two in a word of five or more; else 1.
ai_nearest() {
  awk -v w="$1" -v known="$2" '
    BEGIN {
      n = split(known, vs, " ")
      best = ""; best_d = 99; la = length(w)
      for (k = 1; k <= n; k++) {
        b = vs[k]; lb = length(b)
        for (i = 0; i <= la; i++) d[i, 0] = i
        for (j = 0; j <= lb; j++) d[0, j] = j
        for (i = 1; i <= la; i++) {
          for (j = 1; j <= lb; j++) {
            cost = (substr(w, i, 1) == substr(b, j, 1)) ? 0 : 1
            m = d[i - 1, j] + 1
            if (d[i, j - 1] + 1 < m) m = d[i, j - 1] + 1 # mutation: ignore + 0 gives the same m
            if (d[i - 1, j - 1] + cost < m) m = d[i - 1, j - 1] + cost
            d[i, j] = m
          }
        }
        if (d[la, lb] < best_d) { best_d = d[la, lb]; best = b }
      }
      max_d = (la <= 4) ? 1 : 2
      if (best_d <= max_d) { print best; exit 0 }
      exit 1
    }
  '
}
