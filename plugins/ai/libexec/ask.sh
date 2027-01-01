#!/usr/bin/env bash
# shellcheck disable=SC2034,SC1091
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot ai ask QUESTION`: ask an agent about these dotfiles, with the lines of
# their docs and shell configuration that have the words of the question.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"

# The dotfiles: the shells export DOTFILES_DIR; anything else asks chezmoi.
if [[ ! -f "${DOTFILES_DIR:-}/lib/dot/ui.sh" ]]; then
  DOTFILES_DIR="$(chezmoi source-path 2>/dev/null)" || DOTFILES_DIR=""
  DOTFILES_DIR="${DOTFILES_DIR%/defaults}"
  [[ -f "$DOTFILES_DIR/lib/dot/ui.sh" ]] || DOTFILES_DIR="$HOME/.dotfiles"
fi
if [[ ! -f "$DOTFILES_DIR/lib/dot/ui.sh" ]]; then
  echo "dot ai ask: the dotfiles were not found. Set DOTFILES_DIR to their folder." >&2
  exit 1
fi

QUERY="$*" # quoted or not: every word is part of the question
if [[ -z "$QUERY" ]]; then
  echo "Usage: dot ai ask 'your question'"
  exit 1
fi

# search_words WORD...: the words worth a search, joined for rg. "how do I" is
# in every file, so a word counts from four letters on, unless none has them.
search_words() {
  local word words=""
  for word in "$@"; do
    [[ ${#word} -lt 4 ]] || words+="${words:+|}$word"
  done
  [[ -n "$words" ]] || words="$(printf '%s' "$*" | tr ' ' '|')"
  printf '%s' "$words"
}

# dotfiles_context WORDS: the lines about WORDS in the docs and the shell
# configuration (the chezmoi source root is defaults/, see .chezmoiroot), from
# the twenty files that have most of them. At most 40000 bytes: Linux takes no
# argument over 128 KiB, and each page is paid for.
dotfiles_context() {
  local file
  local -a files=() rg_words=(rg -i -w --no-messages -g '!archive' -g '!IMPLEMENTATION-PLAN.md')
  while IFS= read -r file; do
    files+=("$file")
  done < <("${rg_words[@]}" --count-matches -e "$1" "$DOTFILES_DIR/docs" "$DOTFILES_DIR/defaults/dot_config/shell" \
    "$DOTFILES_DIR/defaults/.chezmoitemplates" | sort -t: -k2,2nr | head -n 20 | sed 's/:[0-9]*$//')
  ((${#files[@]} > 0)) || return 0
  "${rg_words[@]}" --no-filename --no-line-number -C 2 -m 10 -e "$1" "${files[@]}" | head -c 40000
}

ui_info "Searching dotfiles context for: $QUERY..."
# shellcheck disable=SC2086 # the words, quoted or not
CONTEXT="$(set -f && dotfiles_context "$(search_words $QUERY)")" || true

if [[ -z "$CONTEXT" ]]; then
  CONTEXT="No specific context found in the local repository."
fi

# We use the 'architect' pattern to ensure the AI knows how to interpret dotfiles
ui_info "Generating context-aware answer..."
dot ai run claude --pattern architect "Answer the following question based on this local dotfiles context:
---
$CONTEXT
---
User Question: $QUERY"
