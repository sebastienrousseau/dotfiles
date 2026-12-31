#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot theme font list [--json]`: the monospaced and Nerd Fonts installed for
# this user, and whether the one the terminals are set to is among them.
# fontconfig answers when it is here; on macOS the font folders do.
# Exit codes: 0, or 1 when nothing can say which fonts there are.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/sdk.sh"
# shellcheck source=../../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/log.sh"
# shellcheck source=../../../../lib/dot/probe.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/probe.sh"

# fonts_configured: terminal_font_family, as the templates have it.
fonts_configured() {
  sed -n 's/^terminal_font_family[[:space:]]*=[[:space:]]*"\(.*\)".*/\1/p' \
    "$SCRIPT_DIR/../../../../defaults/.chezmoidata.toml" 2>/dev/null | head -n 1
}

# fonts_files: family names from the file names in macOS's font folders:
# JetBrainsMonoNerdFont-Bold.ttf is JetBrainsMonoNerdFont.
fonts_files() {
  local file
  for file in "$HOME/Library/Fonts"/*NerdFont* "${DOT_FONTS:-/Library/Fonts}"/*NerdFont*; do
    [[ -f "$file" ]] || continue
    file="${file##*/}" file="${file%.*}"
    printf '%s\n' "${file%%-*}"
  done
}

# fonts_names: the families, one a line; status 1 when nothing can say.
fonts_names() {
  if command -v fc-list >/dev/null 2>&1; then
    { dot_probe 10 fc-list :spacing=mono family && dot_probe 10 fc-list : family | { grep 'Nerd Font' || true; }; } |
      sed 's/,.*//; s/\\//g' | sort -u
  elif [[ "$(dot_platform_id)" == macos ]]; then
    fonts_files | sort -u
  else
    return 1
  fi
}

# fonts_same A B: the same family, whatever the spaces: a file name has none.
fonts_same() { [[ -n "$1" && "${1// /}" == "${2// /}" ]]; }

# fonts_json CONFIGURED INSTALLED NAMES
fonts_json() {
  local name sep=""
  printf '{"schema":"theme/fonts.v1","configured":%s,"configured_installed":%s,"fonts":' "$(_dot_json_str "$1")" "$2"
  if [[ "$2" == null ]]; then
    printf 'null}\n'
    return 0
  fi
  printf '['
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    printf '%s{"family":%s,"nerd_font":%s}' "$sep" "$(_dot_json_str "$name")" \
      "$([[ "${name// /}" == *NerdFont* ]] && echo true || echo false)"
    sep=","
  done <<<"$3"
  printf ']}\n'
}

# fonts_text CONFIGURED INSTALLED NAMES
fonts_text() {
  local name
  ui_header "Terminal fonts"
  while IFS= read -r name; do
    if fonts_same "$1" "$name"; then ui_ok "$name" "the terminals use it"; elif [[ -n "$name" ]]; then ui_info "$name"; fi
  done <<<"$3"
  case "$2" in
    false) ui_warn "$1" "the terminals ask for it, and it is not installed: dot theme font install" ;;
    null) ui_warn "Fonts" "unknown: fc-list is not installed or did not answer" ;;
  esac
}

fonts_main() {
  local show=fonts_text configured names installed=false name
  case "${1:-}" in
    --json | -j) show=fonts_json ;;
    "") ;;
    *) dot_usage_error "unexpected argument '$1'" "dot theme font list [--json]" ;;
  esac
  configured="$(fonts_configured)"
  names="$(fonts_names)" || installed=null
  while IFS= read -r name; do
    ! fonts_same "$configured" "$name" || installed=true
  done <<<"$names"
  "$show" "$configured" "$installed" "$names"
  [[ "$installed" != null ]]
}

fonts_main "$@"
