#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot system settings show [--json]`: each setting `dot system settings
# apply` sets (settings.sh), as it is now and as it would be. It changes
# nothing and needs no root. DOTFILES_PROFILE picks the Linux values, as for
# apply; DOT_PROC (/proc) is a fixture in tests.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/sdk.sh"
# shellcheck source=../../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/log.sh"
# shellcheck source=../../../../lib/dot/probe.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/probe.sh"
# shellcheck source=settings.sh
source "$SCRIPT_DIR/settings.sh"

# show_status NOW WANTED: applied, differs, or unknown when NOW is empty, in
# REPLY.
show_status() {
  if [[ -z "$1" ]]; then
    REPLY=unknown
  elif [[ "$1" == "$2" ]]; then
    REPLY=applied
  else
    REPLY=differs
  fi
}

# show_linux: "key|now|wanted|status" rows.
show_linux() {
  local key wanted file REPLY
  local -a now
  while IFS='|' read -r _ key wanted; do
    file="${DOT_PROC:-/proc}/sys/${key//.//}" now=()
    # Its words with one space between them; read ends with 1, at the end.
    [[ ! -r "$file" ]] || { read -r -d '' -a now <"$file" || true; } 2>/dev/null
    show_status "${now[*]:-}" "$wanted"
    printf '%s|%s|%s|%s\n' "$key" "${now[*]:-}" "$wanted" "$REPLY"
  done < <(tuning_linux "$1")
}

# show_macos: the same. A key macOS has no value for is "default".
show_macos() {
  local domain key type wanted now REPLY
  while IFS='|' read -r _ domain key type wanted; do
    now=""
    if command -v defaults >/dev/null 2>&1; then
      now="$(dot_probe 5 defaults read "$domain" "$key" || true)"
      now="${now:-default}"
    fi
    case "$type:$now" in bool:1) now=true ;; bool:0) now=false ;; esac
    [[ "$domain" != -g ]] || domain=NSGlobalDomain
    show_status "$now" "$wanted"
    printf '%s|%s|%s|%s\n' "$domain $key" "$now" "$wanted" "$REPLY"
  done < <(tuning_macos)
}

# show_json PROFILE ROWS
show_json() {
  local key now wanted status sep="" profile=null
  [[ -z "$1" ]] || profile="\"$1\""
  printf '{"schema":"system/settings.v1","platform":"%s","profile":%s,"settings":[' "$(dot_platform_id)" "$profile"
  while IFS='|' read -r key now wanted status; do
    if [[ -n "$now" ]]; then now="$(_dot_json_str "$now")"; else now=null; fi
    printf '%s{"name":"%s","now":%s,"wanted":"%s","status":"%s"}' "$sep" "$key" "$now" "$wanted" "$status"
    sep=","
  done <<<"$2"
  printf ']}\n'
}

# show_text PROFILE ROWS
show_text() {
  local key now wanted status
  ui_header "OS settings${1:+, $1 profile}"
  while IFS='|' read -r key now wanted status; do
    case "$status" in
      applied) ui_ok "$key" "$now" ;;
      differs) ui_info "$key" "$now; apply sets $wanted" ;;
      *) ui_warn "$key" "unknown; apply sets $wanted" ;;
    esac
  done <<<"$2"
}

show_main() {
  local show=show_text profile="" rows
  case "${1:-}" in
    --json | -j) show=show_json ;;
    "") ;;
    *) dot_usage_error "unexpected argument '$1'" "dot system settings show [--json]" ;;
  esac
  case "$(dot_platform_id)" in
    macos) rows="$(show_macos)" ;;
    linux | wsl)
      profile="${DOTFILES_PROFILE:-laptop}"
      tuning_linux "$profile" >/dev/null || dot_usage_error "DOTFILES_PROFILE is '$profile', not laptop, desktop or server"
      rows="$(show_linux "$profile")"
      ;;
    *)
      ui_err "Settings" "dot manages OS settings on macOS and Linux only"
      exit 1
      ;;
  esac
  "$show" "$profile" "$rows"
}

show_main "$@"
