#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot system show [--json]`: the hardware and the system of this machine.
# What cannot be read is unknown (null in JSON). DOT_PROC (/proc), DOT_SYSFS
# (/sys) and DOT_ETC (/etc) are fixtures in tests.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/sdk.sh"
# shellcheck source=../../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/log.sh"
# shellcheck source=../../../../lib/dot/probe.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../../lib/dot}/probe.sh"

HOST_ROWS=""

# host_row KEY VALUE
host_row() { HOST_ROWS="$HOST_ROWS$1|$2"$'\n'; }

# host_ask COMMAND...: its first line, or nothing.
host_ask() {
  command -v "$1" >/dev/null 2>&1 || return 0
  { dot_probe 5 "$@" || true; } | head -n 1
}

# host_file FILE: its first line without the NUL a device tree ends in.
host_file() { [[ ! -r "$1" ]] || { tr -d '\000' <"$1" | head -n 1; }; }

host_linux() {
  local proc="${DOT_PROC:-/proc}" sys="${DOT_SYSFS:-/sys}" model
  host_row os "$(sed -n 's/^PRETTY_NAME=//p' "${DOT_ETC:-/etc}/os-release" 2>/dev/null | tr -d "\"'" | head -n 1 || true)"
  model="$(host_file "$sys/devices/virtual/dmi/id/product_name")"
  host_row model "${model:-$(host_file "$sys/firmware/devicetree/base/model")}"
  host_row cpu "$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' "$proc/cpuinfo" 2>/dev/null | head -n 1 || true)"
  host_row cores "$(awk '/^processor/ { n++ } END { if (n) print n }' "$proc/cpuinfo" 2>/dev/null || true)"
  host_row memory_bytes "$(awk '/^MemTotal:/ { printf "%.0f\n", $2 * 1024 }' "$proc/meminfo" 2>/dev/null || true)"
  host_row uptime_seconds "$(awk '{ printf "%d\n", $1 }' "$proc/uptime" 2>/dev/null || true)"
}

host_macos() {
  local version boot
  version="$(host_ask sw_vers -productVersion)"
  host_row os "${version:+macOS $version}"
  host_row model "$(host_ask sysctl -n hw.model)"
  host_row cpu "$(host_ask sysctl -n machdep.cpu.brand_string)"
  host_row cores "$(host_ask sysctl -n hw.ncpu)"
  host_row memory_bytes "$(host_ask sysctl -n hw.memsize)"
  # { sec = 1700000000, usec = 0 } Tue Nov 14 ...
  boot="$(host_ask sysctl -n kern.boottime | sed -n 's/.*[{ ]sec = \([0-9]*\).*/\1/p')"
  host_row uptime_seconds "${boot:+$(($(date +%s) - boot))}"
}

host_read() {
  local disk
  host_row hostname "$(host_ask uname -n)"
  host_row kernel "$(host_ask uname -sr)"
  host_row arch "$(host_ask uname -m)"
  case "$(dot_platform_id)" in
    macos) host_macos ;;
    linux | wsl) host_linux ;;
    *) for disk in os model cpu cores memory_bytes uptime_seconds; do host_row "$disk" ""; done ;;
  esac
  disk="$({ df -Pk "$HOME" 2>/dev/null || true; } | awk 'NR == 2 { printf "%.0f %.0f\n", $2 * 1024, $4 * 1024 }')"
  host_row disk_bytes "${disk% *}"
  host_row disk_free_bytes "${disk#* }"
}

host_json() {
  local key value
  printf '{"schema":"system/host.v1","platform":"%s"' "$(dot_platform_id)"
  while IFS='|' read -r key value; do
    [[ -n "$key" ]] || continue
    case "$key:$value" in
      *:) value=null ;;
      cores:* | *_bytes:* | *_seconds:*) [[ "$value" =~ ^(0|[1-9][0-9]*)$ ]] || value=null ;;
      *) value="$(_dot_json_str "$value")" ;;
    esac
    printf ',"%s":%s' "$key" "$value"
  done <<<"$HOST_ROWS"
  printf '}\n'
}

host_text() {
  local key value
  ui_header "This machine"
  while IFS='|' read -r key value; do
    [[ -n "$key" ]] || continue
    case "$key:$value" in
      *:) value=unknown ;;
      *_bytes:*) value="$(awk -v n="$value" 'BEGIN { printf "%.1f GiB", n / 1073741824 }')" ;;
      *_seconds:*) value="$((value / 86400)) days $((value % 86400 / 3600)) hours" ;;
    esac
    key="${key%_bytes}" key="${key%_seconds}"
    ui_info "${key//_/ }" "$value"
  done <<<"$HOST_ROWS"
}

host_main() {
  local show=host_text
  case "${1:-}" in
    --json | -j) show=host_json ;;
    "") ;;
    *) dot_usage_error "unexpected argument '$1'" "dot system show [--json]" ;;
  esac
  host_read
  "$show"
}

host_main "$@"
