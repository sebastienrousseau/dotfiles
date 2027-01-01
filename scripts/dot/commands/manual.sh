#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot help --manual — open or download the dotfiles manual in multiple formats.
#
# Usage:
#   dot help --manual                   # open HTML manual in browser
#   dot help --manual html              # alias of no-arg
#   dot help --manual pdf               # download + open PDF
#   dot help --manual epub              # download + open EPUB
#   dot help --manual text              # pipe ASCII text to pager
#   dot help --manual markdown          # pipe Markdown source to pager
#   dot help --manual download <fmt>    # save to current directory
#   dot help --manual --offline         # use bundled offline copy
#   dot help --manual --local           # use locally-built _build/manual/
#   DOT_OPENER='open -a Firefox' dot help --manual   # open with another command

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/utils.sh
source "$SCRIPT_DIR/../../../lib/dot/utils.sh"

MANUAL_URL="${DOTFILES_MANUAL_URL:-https://sebastienrousseau.github.io/dotfiles/manual}"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/manual"
OFFLINE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/manual"

MODE="open"
FORMAT="html"
USE_LOCAL=false
USE_OFFLINE=false

# parse_args <args...>: set MODE, FORMAT, USE_LOCAL, USE_OFFLINE, MANUAL_URL.
parse_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      html | html-multi | pdf | epub | text | markdown) FORMAT="$arg" ;;
      download) MODE="download" ;;
      --offline) USE_OFFLINE=true ;;
      --local) USE_LOCAL=true ;;
      --url=*) MANUAL_URL="${arg#*=}" ;;
      --help | -h)
        # The usage block, not the SPDX/copyright header above it.
        sed -n '/^# dot help --manual/,/^[^#]/{/^#/{s/^# \{0,1\}//;p;};}' "$0"
        exit 0
        ;;
      *)
        # Ignoring a typo would open the manual instead of saying so.
        ui_err "manual" "unknown argument: $arg (see: dot help --manual --help)" >&2
        exit 1
        ;;
    esac
  done
}
parse_args "$@"

format_file() {
  case "$1" in
    html) echo "dotfiles.html" ;;
    html-multi) echo "html/index.html" ;;
    pdf) echo "dotfiles.pdf" ;;
    epub) echo "dotfiles.epub" ;;
    text) echo "dotfiles.txt" ;;
    markdown) echo "dotfiles-md.tar.gz" ;;
    *) return 1 ;;
  esac
}

resolve_source() {
  local fmt="$1"
  local fname
  fname="$(format_file "$fmt")"

  if $USE_LOCAL; then
    local src_dir
    src_dir="$(require_source_dir)/_build/manual"
    if [[ -f "$src_dir/$fname" ]]; then
      echo "$src_dir/$fname"
      return 0
    fi
    ui_err "manual" "local build not found at $src_dir/$fname — run bash tools/docs/build-manual.sh" >&2
    return 1
  fi

  if $USE_OFFLINE; then
    if [[ -f "$OFFLINE_DIR/$fname" ]]; then
      echo "$OFFLINE_DIR/$fname"
      return 0
    fi
    ui_err "manual" "offline copy not found at $OFFLINE_DIR/$fname" >&2
    return 1
  fi

  local cache_path="$CACHE_DIR/$fname"
  if [[ ! -f "$cache_path" ]] || [[ $(find "$cache_path" -mtime +7 -print 2>/dev/null | wc -l) -gt 0 ]]; then
    mkdir -p "$(dirname "$cache_path")"
    local url="$MANUAL_URL/$fname"
    ui_info "manual" "fetching $url" >&2
    if ! curl -fsL "$url" -o "$cache_path"; then
      ui_err "manual" "failed to download $url; dot help --manual --offline opens the copy on this machine" >&2
      return 1
    fi
  fi
  echo "$cache_path"
}

open_file() {
  local path="$1"
  # DOT_OPENER replaces the system opener, flags included ("open -a
  # Firefox"); the test framework sets it so no run opens a window.
  if [[ -n "${DOT_OPENER:-}" ]]; then
    local -a opener
    read -r -a opener <<<"$DOT_OPENER"
    "${opener[@]}" "$path"
    return
  fi
  case "$(uname -s)" in
    Darwin)
      # Use the system open explicitly — ~/.local/bin/open is a wrapper
      # that would recurse on itself.
      /usr/bin/open "$path"
      ;;
    Linux)
      if command -v xdg-open &>/dev/null; then
        xdg-open "$path"
      elif command -v gio &>/dev/null; then
        gio open "$path"
      else
        [[ "$path" == *://* ]] || path="file://$path"
        ui_err "manual" "no opener found (xdg-open, gio); use $path"
        return 1
      fi
      ;;
    *)
      ui_info "manual" "saved to: $path"
      ;;
  esac
}

_open_html_or_path() {
  local remote_url="$1" local_path="$2"
  if ! $USE_LOCAL && ! $USE_OFFLINE; then
    open_file "$remote_url"
  else
    open_file "$local_path"
  fi
}

cmd_open() {
  local path
  path="$(resolve_source "$FORMAT")"
  [[ -z "$path" ]] && exit 1

  case "$FORMAT" in
    text)
      ${PAGER:-less} "$path"
      ;;
    markdown)
      local tmpdir
      tmpdir="$(mktemp -d)"
      tar -xzf "$path" -C "$tmpdir"
      ui_info "manual" "Markdown source extracted to: $tmpdir"
      open_file "$tmpdir" 2>/dev/null || true
      ;;
    html) _open_html_or_path "$MANUAL_URL/" "$path" ;;
    html-multi) _open_html_or_path "$MANUAL_URL/html/" "$path" ;;
    *) open_file "$path" ;;
  esac
}

cmd_download() {
  local path
  path="$(resolve_source "$FORMAT")"
  [[ -z "$path" ]] && exit 1
  local dest
  dest="./$(basename "$path")"
  cp "$path" "$dest"
  ui_ok "manual" "saved: $dest"
}

case "$MODE" in
  open) cmd_open ;;
  download) cmd_download ;;
esac
