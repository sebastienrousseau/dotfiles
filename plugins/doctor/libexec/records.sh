#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# What earlier runs left on disk, read and never written:
#
#   records.sh snapshot-list [--json]  the snapshots `dot doctor snapshot new`
#                                      and the first apply took
#   records.sh report-show [--json]    the metrics and events of the last seven
#                                      days, from the log.v1 logs
#
# No check runs here, so both answer at once. Bash 3.2 compatible.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"

RECORDS_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/dot"
RECORDS_DAYS=7

# records_json_or_null TEXT: TEXT as a JSON string, or null when it is empty.
records_json_or_null() {
  if [[ -n "$1" ]]; then _dot_json_str "$1"; else printf 'null'; fi
}

# snapshot_rows: "name|time|os|kernel|version" for each snapshot, oldest
# first, the baseline before the rest. A file that is no snapshot has no time.
snapshot_rows() {
  local file
  for file in "$RECORDS_STATE/config/snapshots"/{baseline,snapshot_*}.json; do
    [[ -f "$file" ]] || continue
    awk -F'"' -v name="$(basename "$file" .json)" '
      $2 != "" && !($2 in v) { v[$2] = $4 }
      END { printf "%s|%s|%s|%s|%s\n", name, v["timestamp"], v["os"], v["kernel"], v["dotfiles_version"] }' "$file"
  done
}

snapshot_json() {
  local rows="$1" sep="" name time os kernel version
  printf '{"schema":"doctor/snapshots.v1","directory":%s,"snapshots":[' "$(_dot_json_str "$RECORDS_STATE/config/snapshots")"
  while IFS='|' read -r name time os kernel version; do
    [[ -n "$name" ]] || continue
    printf '%s{"name":%s,"baseline":%s,"time":%s,"os":%s,"kernel":%s,"dotfiles_version":%s}' "$sep" \
      "$(_dot_json_str "$name")" "$([[ "$name" == baseline ]] && echo true || echo false)" \
      "$(records_json_or_null "$time")" "$(records_json_or_null "$os")" \
      "$(records_json_or_null "$kernel")" "$(records_json_or_null "$version")"
    sep=","
  done <<<"$rows"
  printf ']}\n'
}

snapshot_text() {
  local name time os kernel version
  if [[ -z "$1" ]]; then
    ui_info "Snapshots" "none yet: dot doctor snapshot new"
    return 0
  fi
  ui_table_begin "Snapshot" "Taken" "Dotfiles" "System"
  while IFS='|' read -r name time os kernel version; do
    if [[ -n "$time" ]]; then
      ui_table_add "$name" "$time" "${version:-unknown}" "$os $kernel"
    else
      ui_table_add "$name" "unreadable" "-" "-"
    fi
  done <<<"$1"
  ui_table_end
  ui_info "Kept in" "$RECORDS_STATE/config/snapshots"
}

# report_records CUTOFF: every log.v1 record from CUTOFF on, oldest first.
report_records() {
  local file files=()
  for file in "$RECORDS_STATE"/*/log.jsonl; do
    [[ ! -f "$file" ]] || files+=("$file")
  done
  ((${#files[@]} > 0)) || return 0
  cat "${files[@]}" | _dot_log_keep "$1" | sort -s -t'"' -k8,8
}

# report_rows: the records on stdin as "metric|name|unit|runs|first|last" and
# "event|name|count" rows. A metric whose value is no number is left out.
report_rows() {
  awk '
    function field(key,   text) {
      if (!match($0, "\"" key "\":\"[^\"]*\"")) return ""
      text = substr($0, RSTART, RLENGTH)
      return substr(text, length(key) + 5, length(text) - length(key) - 5)
    }
    { event = field("event") }
    event == "metric" {
      name = field("name"); value = field("value")
      if (value !~ /^-?(0|[1-9][0-9]*)(\.[0-9]+)?$/ || name !~ /^[A-Za-z0-9_.-]+$/) next
      if (!(name in runs)) { order[++metrics] = name; first[name] = value }
      runs[name]++; last[name] = value; unit[name] = field("unit")
      next
    }
    event == "apply_start" { applies++ }
    event == "rollback_end" { rollbacks++ }
    event == "heal_complete" { repairs++ }
    /"level":"error"/ { errors++ }
    END {
      for (i = 1; i <= metrics; i++) {
        name = order[i]
        printf "metric|%s|%s|%d|%s|%s\n", name, unit[name], runs[name], first[name], last[name]
      }
      printf "event|applies|%d\nevent|rollbacks|%d\nevent|repairs|%d\nevent|errors|%d\n", applies, rollbacks, repairs, errors
    }'
}

# report_json ROWS FROM TO
report_json() {
  local kind name unit runs first last sep=""
  printf '{"schema":"doctor/report.v1","days":%d,"from":"%s","to":"%s","metrics":[' "$RECORDS_DAYS" "$2" "$3"
  while IFS='|' read -r kind name unit runs first last; do
    [[ "$kind" == metric ]] || continue
    printf '%s{"name":%s,"unit":%s,"runs":%d,"first":%s,"last":%s}' "$sep" \
      "$(_dot_json_str "$name")" "$(_dot_json_str "$unit")" "$runs" "$first" "$last"
    sep=","
  done <<<"$1"
  printf '],"events":{'
  sep=""
  while IFS='|' read -r kind name runs; do
    [[ "$kind" == event ]] || continue
    printf '%s"%s":%d' "$sep" "$name" "$runs"
    sep=","
  done <<<"$1"
  printf '}}\n'
}

# report_text ROWS FROM
report_text() {
  local kind name unit runs first last counts=""
  ui_header "The last $RECORDS_DAYS days, since ${2%%T*}"
  if [[ "$1" != metric* ]]; then
    ui_info "Metrics" "none recorded: dot doctor check, dot doctor status and dot doctor perf measure record them"
  else
    ui_table_begin "Metric" "First" "Last" "Unit" "Runs"
    while IFS='|' read -r kind name unit runs first last; do
      [[ "$kind" != metric ]] || ui_table_add "$name" "$first" "$last" "$unit" "$runs"
    done <<<"$1"
    ui_table_end
  fi
  while IFS='|' read -r kind name runs; do
    [[ "$kind" != event ]] || counts+="${counts:+, }$runs $name"
  done <<<"$1"
  ui_info "Events" "$counts"
}

records_main() {
  local verb="${1:-}" json=0 rows from to
  case "${2:-}" in
    --json | -j) json=1 ;;
    "") ;;
    *) dot_usage_error "unexpected argument '$2'" "dot doctor ${verb/-/ } [--json]" ;;
  esac
  case "$verb" in
    snapshot-list)
      rows="$(snapshot_rows)"
      if ((json)); then snapshot_json "$rows"; else snapshot_text "$rows"; fi
      ;;
    report-show)
      from="$(_dot_log_cutoff "$RECORDS_DAYS")" || return $?
      to="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
      rows="$(report_records "$from" | report_rows)"
      if ((json)); then report_json "$rows" "$from" "$to"; else report_text "$rows" "$from"; fi
      ;;
    *) dot_unknown_command doctor "doctor $verb" ;;
  esac
}

records_main "$@"
