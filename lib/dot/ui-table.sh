#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/ui.sh, whose primitives it uses; inherits set -euo pipefail.
#
# Bash 3.2 compatible (macOS /bin/bash).

# ═══════════════════════════════════════════════════════════════════════
# Table — fixed-width columnar output
#
#   ui_table_header "Name" "Status" "Path"
#   ui_table_row    "rg"   "✓"      "~/.local/bin/rg"
#   ui_table_sep
# ═══════════════════════════════════════════════════════════════════════
_UI_TABLE_WIDTHS=()

# _ui_table_titles <title>...: the header line in the current widths, bold
# when colour is available.
_ui_table_titles() {
  local out="  " i=0 col cell
  for col in "$@"; do
    printf -v cell '%-*s' "${_UI_TABLE_WIDTHS[$i]}" "$col"
    [[ "$UI_COLOR" != "1" ]] || cell="$BOLD$cell$NORMAL"
    out+="$cell"
    ((i++)) || true
  done
  printf '%s\n' "$out"
}

# ui_table_header <title...> — print the titles now and set the column widths from them.
ui_table_header() {
  ui_init
  _UI_TABLE_WIDTHS=()
  local col w
  for col in "$@"; do
    w=$((${#col} + 4))
    ((w < 12)) && w=12
    _UI_TABLE_WIDTHS+=("$w")
  done
  _ui_table_titles "$@"
}

# ui_table_row <cell...> — print one row at the widths ui_table_header set.
ui_table_row() {
  # printf -v, not $(printf): the aliases took thousands of processes.
  local out="  " i=0 col w cell
  for col in "$@"; do
    w="${_UI_TABLE_WIDTHS[$i]:-16}"
    printf -v cell '%-*s' "$w" "$col"
    out+="$cell"
    ((i++)) || true
  done
  printf '%s\n' "$out"
}

# ui_table_sep — print a line as wide as the columns.
ui_table_sep() {
  local total=2 w
  # Same bash 3.2 empty-array hazard as ui_table_end: _UI_TABLE_WIDTHS
  # is empty until ui_table_header populates it, so a separator drawn
  # before any header would abort under `set -u`.
  for w in ${_UI_TABLE_WIDTHS[@]+"${_UI_TABLE_WIDTHS[@]}"}; do
    ((total += w)) || true
  done
  printf '  '
  ui_rule $((total - 2))
}

# ═══════════════════════════════════════════════════════════════════════
# Buffered table — accumulates rows then renders via `gum table -p`
# (rounded borders) when gum is on PATH and stdout is a TTY; falls back
# to the existing printf-based ui_table_header/row otherwise.
#
#   ui_table_begin "Tool" "Version" "Source" "Requested"
#   ui_table_add   "node" "24.14.0" "~/.dotfiles/mise.toml" "24.14.0"
#   ui_table_add   "node" "25.9.0"  ""                       ""
#   ui_table_end
#
# Cells may contain anything except ASCII US (0x1f), the internal row
# separator. Empty cells render as blank in both modes.
#
# Environment overrides:
#   DOTFILES_NO_TUI=1   force the printf fallback even if gum is installed
#   NO_COLOR=…          standard convention; also forces the fallback
# ═══════════════════════════════════════════════════════════════════════
_UI_TABLE_HEADERS=()
_UI_TABLE_ROWS=()

# ui_table_begin <title...> — start a table that is drawn as a whole by ui_table_end.
ui_table_begin() {
  _UI_TABLE_HEADERS=("$@")
  _UI_TABLE_ROWS=()
}

# ui_table_add <cell...> — add a row to it; 1 when no table was started.
ui_table_add() {
  if [[ "${#_UI_TABLE_HEADERS[@]}" -eq 0 ]]; then
    return 1
  fi
  local IFS=$'\x1f'
  _UI_TABLE_ROWS+=("$*")
}

_ui_table_emit_tsv() {
  local _hdr IFS=$'\x1f'
  _hdr="${_UI_TABLE_HEADERS[*]}"
  printf '%s\n' "$_hdr"
  ((${#_UI_TABLE_ROWS[@]} == 0)) || printf '%s\n' "${_UI_TABLE_ROWS[@]}"
}

_ui_table_try_dot_ui() {
  [[ -t 1 ]] && _ui_dot_ui_ok || return 1
  _ui_export_theme_colors
  _ui_table_emit_tsv | dot-ui table 2>/dev/null
}

_ui_table_try_gum() {
  command -v gum >/dev/null 2>&1 || return 1
  [[ -t 1 && "${DOTFILES_NO_TUI:-0}" != "1" && -z "${NO_COLOR:-}" ]] || return 1
  [[ "${DOTFILES_ACCESSIBILITY:-0}" != "1" ]] || return 1
  local border_fg="${DOTFILES_TABLE_BORDER_FG:-240}"
  local header_fg="${DOTFILES_TABLE_HEADER_FG:-212}"
  _ui_table_emit_tsv | gum table --print \
    --separator=$'\x1f' \
    --border=rounded \
    --border.foreground="$border_fg" \
    --header.foreground="$header_fg" \
    --padding="0 1" 2>/dev/null
}

# _ui_table_width: the terminal's width in REPLY; false when the output is not
# one. It is kept whole for a file, a pipe and a screen reader.
_ui_table_width() {
  [[ -t 1 && "${DOTFILES_ACCESSIBILITY:-0}" != 1 ]] || return 1
  { REPLY="$(stty size 2>/dev/null <&3)"; } 3>&1 || REPLY=""
  REPLY="${REPLY##* }"
  [[ "$REPLY" =~ ^[1-9][0-9]*$ ]]
}

# _ui_fold TEXT COLUMN: TEXT in REPLY, broken between words for the terminal,
# each further line starting at COLUMN. For prose, not for what is copied.
_ui_fold() {
  local room line="" out="" word margin
  local -a words=()
  _ui_table_width || REPLY=0
  room=$((REPLY - $2))
  REPLY="$1"
  ((room >= 10 && ${#1} > room)) || return 0
  read -ra words <<<"$1"
  printf -v margin '\n%*s' "$2" ""
  for word in "${words[@]}"; do
    if [[ -n "$line" ]] && ((${#line} + 1 + ${#word} > room)); then
      out+="$line$margin" line=""
    fi
    line+="${line:+ }$word"
  done
  REPLY="$out$line"
}

# _ui_table_narrow MAX: take from the widest column until the table fits in
# MAX with its borders and an indent of two; a column keeps 8 characters. False when it fits.
_ui_table_narrow() {
  local i wide total=2 cut=1
  for i in "${_UI_TABLE_WIDTHS[@]}"; do ((total += i + 1)); done
  while ((total >= $1)); do
    wide=0
    for i in "${!_UI_TABLE_WIDTHS[@]}"; do
      ((_UI_TABLE_WIDTHS[i] <= _UI_TABLE_WIDTHS[wide])) || wide="$i"
    done
    ((_UI_TABLE_WIDTHS[wide] > 10)) || break
    ((_UI_TABLE_WIDTHS[wide]--, total--, cut = 0)) || true
  done
  return "$cut"
}

# _ui_table_shorten: end the cells that are too long for the terminal in "…".
_ui_table_shorten() {
  local REPLY r i IFS=$'\x1f'
  local -a _UI_TABLE_WIDTHS=() cells=()
  _ui_table_width || return 0
  _ui_table_fit
  _ui_table_narrow "$REPLY" || return 0
  for r in "${!_UI_TABLE_ROWS[@]}"; do
    _ui_table_split "${_UI_TABLE_ROWS[r]}"
    for i in "${!cells[@]}"; do
      ((${#cells[i]} <= _UI_TABLE_WIDTHS[i] - 2)) || cells[i]="${cells[i]:0:_UI_TABLE_WIDTHS[i]-3}…"
    done
    _UI_TABLE_ROWS[r]="${cells[*]}"
  done
}

# ui_table_end — draw the table with dot-ui, gum or plain text, whichever is there.
ui_table_end() {
  [[ "${#_UI_TABLE_HEADERS[@]}" -gt 0 ]] || return 0
  _ui_table_shorten
  _ui_table_try_dot_ui || _ui_table_try_gum || _ui_table_printf_fallback
  _UI_TABLE_HEADERS=()
  _UI_TABLE_ROWS=()
}

# _ui_table_split <row>: the caller's `cells` (bash's dynamic scope) become
# the row's cells, one for each header, blank where the row has none.
_ui_table_split() {
  local IFS=$'\x1f' i
  local -a fields=()
  read -ra fields <<<"$1"
  cells=()
  for ((i = 0; i < ${#_UI_TABLE_HEADERS[@]}; i++)); do
    cells[i]="${fields[i]:-}"
  done
}

# _ui_table_fit: _UI_TABLE_WIDTHS from the buffered headers and rows, so
# values aren't truncated or collide. Min width 8, +2 padding.
_ui_table_fit() {
  local row i
  local -a cells=("${_UI_TABLE_HEADERS[@]}")
  _UI_TABLE_WIDTHS=()
  for ((i = 0; i < ${#cells[@]}; i++)); do
    _UI_TABLE_WIDTHS[i]="${#cells[i]}"
  done
  for row in ${_UI_TABLE_ROWS[@]+"${_UI_TABLE_ROWS[@]}"}; do
    _ui_table_split "$row"
    for ((i = 0; i < ${#cells[@]}; i++)); do
      ((${#cells[i]} <= _UI_TABLE_WIDTHS[i])) || _UI_TABLE_WIDTHS[i]="${#cells[i]}"
    done
  done
  for ((i = 0; i < ${#cells[@]}; i++)); do
    ((_UI_TABLE_WIDTHS[i] += 2))
    ((_UI_TABLE_WIDTHS[i] >= 8)) || _UI_TABLE_WIDTHS[i]=8
  done
}

_ui_table_printf_fallback() {
  # Local, so the unbuffered API keeps the widths of its own last header.
  local -a _UI_TABLE_WIDTHS=() cells=()
  local row
  ui_init
  _ui_table_fit
  _ui_table_titles "${_UI_TABLE_HEADERS[@]}"
  ui_table_sep
  for row in ${_UI_TABLE_ROWS[@]+"${_UI_TABLE_ROWS[@]}"}; do
    _ui_table_split "$row"
    ui_table_row "${cells[@]}"
  done
}
