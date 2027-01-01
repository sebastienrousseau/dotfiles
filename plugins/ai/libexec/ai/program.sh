#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/ai/libexec/ai.sh; inherits set -euo pipefail.
#
# Where the program dot-ai is. Up to 0.2.582 a script had that name, and it sent
# every word it got to Claude as a question. A rollback brings that script back,
# so it is never started here: the program is then dot-ai-tui, its old name.

# _ai_is_old_ask FILE: FILE is that script, also one that was edited.
_ai_is_old_ask() {
  local start=""
  IFS= read -r -n 2 start <"$1" 2>/dev/null || true
  [[ "$start" == '#!' ]] && head -n 9 "$1" | grep 'Dotfiles AI RAG' >/dev/null
}

# ai_program: print the path of the program; 1 without a word when there is none.
ai_program() {
  local name file
  for name in dot-ai dot-ai-tui; do
    file="$(command -v "$name")" || continue
    _ai_is_old_ask "$file" || {
      printf '%s\n' "$file"
      return 0
    }
  done
  return 1
}
