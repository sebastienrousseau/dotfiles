#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot shell status [--json]`: the login shell, the startup time `dot doctor
# perf` last measured, and the init caches each shell starts from. It reads
# what is there and measures nothing.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck source=../../../lib/dot/probe.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/probe.sh"

# status_version SHELL: its version, or nothing when it does not say.
status_version() {
  [[ -x "$1" ]] || return 0
  { dot_probe 2 "$1" --version || true; } | awk 'match($0, /[0-9]+\.[0-9]+(\.[0-9]+)?/) { print substr($0, RSTART, RLENGTH); exit }'
}

# status_startup: "milliseconds time" of the newest measured startup.
status_startup() {
  local file
  for file in "${XDG_STATE_HOME:-$HOME/.local/state}"/dot/*/log.jsonl; do
    [[ -f "$file" ]] && awk '
      /"name":"shell_startup_mean"/ && match($0, /"value":"[0-9]+(\.[0-9]+)?"/) {
        value = substr($0, RSTART + 9, RLENGTH - 10)
        if (match($0, /"time":"[^"]+"/)) print value, substr($0, RSTART + 8, RLENGTH - 9)
      }' "$file"
  done | sort -k2,2 | tail -n 1
}

# status_caches: "shell files days" for each shell with init caches, days the
# age of the oldest.
status_caches() {
  local shell file files oldest mtime now
  now="$(date +%s)"
  for shell in zsh bash fish nushell; do
    files=0 oldest="$now"
    for file in "${XDG_CACHE_HOME:-$HOME/.cache}/$shell"/*; do
      case "$file" in *-init.zsh | *-init.bash | *-init.fish | */nushell/*.nu) ;; *) continue ;; esac
      mtime="$(stat -c %Y "$file" 2>/dev/null || stat -f %m "$file" 2>/dev/null)" || continue
      files=$((files + 1))
      ((mtime >= oldest)) || oldest="$mtime"
    done
    ((files == 0)) || printf '%s %d %d\n' "$shell" "$files" "$(((now - oldest) / 86400))"
  done
}

status_or_null() { if [[ -n "$1" ]]; then _dot_json_str "$1"; else printf 'null'; fi; }

# status_json SHELL VERSION MS TIME CACHES
status_json() {
  local shell files days sep=""
  printf '{"schema":"shell/status.v1","login_shell":%s,"version":%s,"startup_ms":%s,"startup_measured":%s,"caches":[' \
    "$(status_or_null "$1")" "$(status_or_null "$2")" "${3:-null}" "$(status_or_null "$4")"
  while read -r shell files days; do
    [[ -n "$shell" ]] || continue
    printf '%s{"shell":"%s","files":%d,"oldest_days":%d}' "$sep" "$shell" "$files" "$days"
    sep=","
  done <<<"$5"
  printf ']}\n'
}

# status_text SHELL VERSION MS TIME CACHES
status_text() {
  local shell files days
  ui_header "Shell"
  ui_info "Login shell" "${1:-unknown}${2:+ ($2)}"
  if [[ -n "$3" ]]; then
    ui_info "Startup" "$3 ms, measured $4"
  else
    ui_info "Startup" "not measured yet: dot doctor perf measure"
  fi
  [[ -n "$5" ]] || ui_info "Init caches" "none; the next shell writes them"
  while read -r shell files days; do
    [[ -z "$shell" ]] || ui_info "$shell caches" "$files, the oldest $days days old (dot shell update)"
  done <<<"$5"
}

status_main() {
  local ms="" when="" show=status_text
  case "${1:-}" in
    --json | -j) show=status_json ;;
    "") ;;
    *) dot_usage_error "unexpected argument '$1'" "dot shell status [--json]" ;;
  esac
  read -r ms when <<<"$(status_startup)" || true
  "$show" "${SHELL:-}" "$(status_version "${SHELL:-}")" "$ms" "$when" "$(status_caches)"
}

status_main "$@"
