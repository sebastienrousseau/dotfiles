#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031,SC2034,SC2317,SC2329
# proofs/Dotfiles/Log.lean says how an event becomes a line of the log, which
# events are written and which records a prune drops. Here lib/dot/log.sh does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-log.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
unset DOT_LOG_LEVEL DOT_VERBOSE DOT_LOG_DOMAIN DOT_DOMAIN
source "$REPO_ROOT/lib/dot/log.sh"

to_hex() { printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'; }
string_row() {
  local rest="$1" escaped="" value
  while [[ -n "$rest" ]]; do
    escaped+="\\x${rest:0:2}"
    rest="${rest:2}"
  done
  printf -v value '%b' "$escaped"
  printf '%s\t%s\n' "$1" "$(to_hex "$(_dot_json_str "$value")")"
}
test_start "a_text_is_written_as_in_the_model"
proof_replay log-strings string_row
in_c() { (LC_ALL=C && string_row "$1"); }
proof_replay log-strings in_c

field_row() {
  local line
  line="$(dot_log_record info e "$1=v")"
  line="${line#*\"data\":\{}"
  printf '%s\t%s\n' "$1" "${line%\}\}}"
}
test_start "a_secret_is_masked_where_the_model_masks_it"
proof_replay log-fields field_row

level_row() {
  local written=no
  [[ "$1" == - ]] || local DOT_LOG_LEVEL="$1"
  DOT_LOG_DOMAIN=levels DOT_VERBOSE="$([[ "$2" != yes ]] || echo 1)" dot_log "$3" e
  [[ ! -s "$XDG_STATE_HOME/dot/levels/log.jsonl" ]] || written=yes
  rm -rf "${XDG_STATE_HOME:?}/dot/levels"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$written"
}
test_start "an_event_is_written_when_the_model_writes_it"
proof_replay log-levels level_row

LOG="$WORK/log.jsonl"
# lines RECORDS: a line for each `day:number`; read_back: the records again.
lines() {
  local r
  for r in $1; do
    if [[ "$r" == -:* ]]; then
      echo "no time in ${r#*:}"
    else
      echo "{\"schema\":\"cli/log.v1\",\"time\":\"2026-01-0${r%:*}T10:00:00Z\",\"n\":${r#*:}}"
    fi
  done
}
read_back() {
  sed -e 's/^no time in /-:/' -e 's/^.*2026-01-0\([0-9]\).*"n":\([0-9]*\)}$/\1:\2/' "$LOG" | tr '\n' ' ' | sed 's/ $//'
}
prune_row() {
  # What others write while the records are being filtered.
  meanwhile() {
    lines "$late" >>"$LOG.prune.$$"
    [[ -z "$new" ]] || lines "$new" >>"$LOG"
    _dot_log_keep "$1"
  }
  local late="$2" new="$3"
  lines "$1" >"$LOG"
  _dot_log_prune_file "$LOG" 2026-01-05T00:00:00Z meanwhile
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(read_back)"
}
test_start "a_prune_keeps_what_the_model_keeps"
proof_replay log-prune prune_row
assert_equals "$LOG" "$(find "$WORK" -maxdepth 1 -name 'log.jsonl*')" "and leaves no other file"

dated_row() {
  local r
  for r in $1; do
    if [[ "$r" == -:* ]]; then echo "  trace ${r#*:}"; else echo "[2026-01-0${r%:*} 10:00] ${r#*:}"; fi
  done >"$LOG"
  _dot_log_prune_file "$LOG" 2026-01-05T00:00:00Z _dot_log_keep_dated
  printf '%s\t%s\n' "$1" "$(sed -e 's/^  trace /-:/' -e 's/^\[2026-01-0\([0-9]\) 10:00\] /\1:/' "$LOG" | tr '\n' ' ' | sed 's/ $//')"
}
test_start "a_plain_log_keeps_what_the_model_keeps"
proof_replay log-dated dated_row

print_summary
