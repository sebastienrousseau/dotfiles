# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# 🆄🆄🅸🅳 🅰🅻🅸🅰🆂🅴🆂

_uuid_to_clipboard() {
  local value="$1" cmd
  for cmd in cb pbcopy clip.exe wl-copy; do
    if command -v "$cmd" >/dev/null 2>&1; then
      printf "%s" "$value" | "$cmd"
      return 0
    fi
  done
  if command -v xclip >/dev/null 2>&1; then
    printf "%s" "$value" | xclip -selection clipboard
  fi
}

# uuid: Generate a UUID and copy it to the clipboard.
uuid_copy() {
  local value=""
  if command -v uuidgen >/dev/null 2>&1; then
    value="$(uuidgen | tr -d '\n' | tr '[:upper:]' '[:lower:]')"
  # The program, not the alias below: zsh expands an alias in `$( )` when that
  # runs, so uuid called itself, and each call the next, without end.
  elif (
    unalias uuid 2>/dev/null || true
    command -v uuid
  ) >/dev/null 2>&1; then
    value="$(command uuid | tr -d '\n' | tr '[:upper:]' '[:lower:]')"
  else
    echo "uuid/uuidgen not available" >&2
    return 1
  fi

  _uuid_to_clipboard "$value"
  printf "%s\n" "$value"
  return 0
}
alias uuid='uuid_copy' # Generate a lowercase UUID, copy it and print it
