#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot security status` and `dot security firewall|telemetry|dns|lock|usb
# show`: what is set now (settings.sh), as rows or as security/status.v1.
#
# Usage: settings-show.sh all|NAME [--json]
# Exit codes: 0 everything asked about passes, 1 something fails or is
# unknown (as dot fleet posture show), 64 usage.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck source=settings.sh
source "$SCRIPT_DIR/settings.sh"

# show_json NAME: the control last read, as one JSON object.
show_json() {
  local value sep=""
  printf '{"name":"%s","status":"%s","detail":%s,"values":{' "$1" "$SEC_STATUS" "$(_dot_json_str "$SEC_DETAIL")"
  for value in ${SEC_VALUES[@]+"${SEC_VALUES[@]}"}; do
    printf '%s"%s":%s' "$sep" "${value%%=*}" "$(_dot_json_str "${value#*=}")"
    sep=","
  done
  printf '}}'
}

# show_row NAME VALUES: the same as text, with what was read when VALUES is 1.
show_row() {
  local value
  case "$SEC_STATUS" in
    pass) ui_ok "$1" "$SEC_DETAIL" ;;
    fail) ui_fail "$1" "$SEC_DETAIL" ;;
    *) ui_warn "$1" "unknown: $SEC_DETAIL" ;;
  esac
  [[ "$2" == 1 ]] || return 0
  for value in ${SEC_VALUES[@]+"${SEC_VALUES[@]}"}; do
    ui_info "${value%%=*}" "${value#*=}"
  done
}

# show_known NAME: NAME is a setting, or all of them; anything else is a usage error.
show_known() {
  [[ " all $(security_settings) " == *" $1 "* ]] ||
    dot_usage_error "unknown setting '$1'" "dot security status|firewall show|telemetry show|dns show|lock show|usb show [--json]"
}

show_main() {
  local asked="${1:-all}" json=0 values=1 name sep="" rc=0
  case "${2:-}" in
    --json | -j) json=1 ;;
    "") ;;
    *) dot_usage_error "unexpected argument '$2'" "dot security status|firewall show|telemetry show|dns show|lock show|usb show [--json]" ;;
  esac
  show_known "$asked"
  [[ "$asked" != all ]] || asked="$(security_settings)" values=0
  if ((json)); then
    printf '{"schema":"security/status.v1","platform":"%s","controls":[' "$(dot_platform_id)"
  else
    ui_header "Security settings"
  fi
  for name in $asked; do
    security_read "$name"
    [[ "$SEC_STATUS" == pass ]] || rc=1
    if ((json)); then
      printf '%s' "$sep"
      show_json "$name"
      sep=","
    else
      show_row "$name" "$values"
    fi
  done
  ((json == 0)) || printf ']}\n'
  return "$rc"
}

show_main "$@"
