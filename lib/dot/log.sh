#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by the dot CLI's commands and plugins (SDK); inherits set -euo pipefail.
#
# One log, one schema (log.v1, schemas/cli/log.v1.schema.json): every event
# is a JSON line in $XDG_STATE_HOME/dot/<domain>/log.jsonl, the domain being
# the command's (DOT_LOG_DOMAIN, which bin/dot exports, or a plugin's
# DOT_DOMAIN), else cli. Metrics, the agent session log and fleet events are
# log.v1 events too, in their domain's log.
#
#   dot_log info apply_start source=chezmoi    # level, event, data fields
#   dot_metric shell_startup 142 ms            # a "metric" event
#
# Levels are debug, info, warn and error. Events below DOT_LOG_LEVEL (info,
# or debug when -v set DOT_VERBOSE) are not written. Records older than
# DOT_LOG_RETENTION_DAYS (30) are pruned by dot_log_prune, which the
# maintenance job runs. Metadata only: callers log names, counts and ids,
# never prompts or file contents.

# Re-source guard: re-sourcing would mint a new DOT_TRACE_ID and break
# correlation across modules that already captured the original.
[[ "${_DOT_LIB_LOG_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_LOG_LOADED=1

# _dot_trace_id_new: set DOT_TRACE_ID to 12 random hex digits (O7). bash
# 5.1's SRANDOM (getrandom(2)) costs no fork; older bash reads
# /dev/urandom. The digits of `date +%s%N` it replaces ended in 000 on
# macOS, whose date has microseconds at best.
_dot_trace_id_new() {
  if [[ -n "${SRANDOM:-}" ]]; then
    printf -v DOT_TRACE_ID '%08x%04x' "$SRANDOM" "$((SRANDOM & 0xffff))"
  else
    DOT_TRACE_ID="$(od -An -N6 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')" || DOT_TRACE_ID=""
  fi
  [[ -n "$DOT_TRACE_ID" ]] || DOT_TRACE_ID="$$$(date +%s)"
}

# Correlation ID for tracing across commands in a single invocation
[[ -n "${DOT_TRACE_ID:-}" ]] || _dot_trace_id_new
export DOT_TRACE_ID

# dot_now_ms: milliseconds since the epoch. bash 5's EPOCHREALTIME costs no
# fork; else date's %N where it gives nanoseconds; else whole seconds.
dot_now_ms() {
  local t="${EPOCHREALTIME:-}"
  if [[ -n "$t" ]]; then
    t="${t/[.,]/}"
    printf '%s\n' "$((10#$t / 1000))"
    return 0
  fi
  t="$(date +%s%N 2>/dev/null)" || t=""
  [[ "$t" =~ ^[0-9]{19}$ ]] || t="$(($(date +%s) * 1000000000))"
  printf '%s\n' "$((t / 1000000))"
}

# dot_agent_checkpoint_dir — print the folder of the agent checkpoints.
dot_agent_checkpoint_dir() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/dot/agent/checkpoints"
}

# dot_jsonl_append FILE PAYLOAD: append PAYLOAD to FILE in cli/legacy, where
# the state migration puts the logs that predate log.v1. Deprecated (SDK v1
# keeps it for plugins): log with dot_log.
dot_jsonl_append() {
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/dot/cli/legacy"
  mkdir -p "$dir" 2>/dev/null || return 0
  { printf '%s\n' "$2"; } 2>/dev/null >>"$dir/$1" || true
}

# dot_log_path DOMAIN: where DOMAIN's log.v1 events go; 64 for a DOMAIN
# that is not a plain name, which could otherwise climb out with `..`.
dot_log_path() {
  [[ "$1" =~ ^[a-z][a-z0-9-]*$ ]] || return 64
  printf '%s/dot/%s/log.jsonl\n' "${XDG_STATE_HOME:-$HOME/.local/state}" "$1"
}

# _dot_log_domain: the domain this process logs to, in REPLY.
_dot_log_domain() {
  REPLY="${DOT_LOG_DOMAIN:-${DOT_DOMAIN:-cli}}"
  [[ "$REPLY" =~ ^[a-z][a-z0-9-]*$ ]] || REPLY=cli
}

# _dot_log_rank LEVEL: debug 0, info 1, warn 2, error 3; 1 for anything else;
# in REPLY, as every helper below that a log line needs: a line costs no
# process on bash 5.
_dot_log_rank() {
  case "$1" in debug) REPLY=0 ;; warn) REPLY=2 ;; error) REPLY=3 ;; *) REPLY=1 ;; esac
}

# _dot_log_wanted LEVEL: true when LEVEL is at or above the threshold.
_dot_log_wanted() {
  local min="${DOT_LOG_LEVEL:-info}" REPLY rank
  [[ -n "${DOT_LOG_LEVEL:-}" || "${DOT_VERBOSE:-0}" != 1 ]] || min=debug
  _dot_log_rank "$1" && rank="$REPLY"
  _dot_log_rank "$min"
  ((rank >= REPLY))
}

# _dot_json_str TEXT: TEXT as a JSON string, quotes included. Control
# characters other than tab, newline and return are dropped.
_dot_json_str() {
  local REPLY
  _dot_json_quote "$1"
  printf '%s' "$REPLY"
}

# _dot_json_quote TEXT: _dot_json_str in REPLY.
_dot_json_quote() {
  local s="$1"
  s="${s//\\/\\\\}" s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}" s="${s//$'\r'/\\r}" s="${s//$'\t'/\\t}"
  [[ "$s" != *[[:cntrl:]]* ]] || s="$(printf '%s' "$s" | LC_ALL=C tr -d '\000-\037\177')"
  REPLY="\"$s\""
}

# _dot_log_secret_key KEY: true when KEY names a secret (token, secret,
# password, api key, credential, auth), whatever its case.
_dot_log_secret_key() {
  local was=-s rc=1
  shopt -q nocasematch || was=-u
  shopt -s nocasematch
  [[ "$1" =~ (token|secret|passw|api_?key|credential|auth) ]] && rc=0
  shopt "$was" nocasematch
  return "$rc"
}

# dot_masked ARGS...: ARGS in MASKED, with *** in the place of each secret
# that can be told by its name: --password=X, --api-key X, TOKEN=X and an
# Authorization header.
dot_masked() {
  local word next="" name
  MASKED=()
  for word in "$@"; do
    name="${word%%=*}"
    if [[ -n "$next" && "$word" != -* ]]; then
      word="***"
    elif [[ "$word" == [Aa]uthorization:* ]]; then
      word="${word%%:*}: ***"
    elif [[ "$word" == *=* ]] && _dot_names_a_secret "$name"; then
      word="$name=***"
    fi
    next=""
    [[ "$word" != -* || "$word" == *=* ]] || ! _dot_names_a_secret "$word" || next=1
    MASKED+=("$word")
  done
}

# _dot_names_a_secret NAME: whether an option or a variable of this name holds
# one. By its end: --max-tokens and --author hold none.
_dot_names_a_secret() {
  local was=-s rc=1
  shopt -q nocasematch || was=-u
  shopt -s nocasematch
  [[ "$1" =~ (^|[-_])(token|secret|password|passwd|passphrase|pwd|api[-_]?key|(access|secret|private)[-_]key|credentials?|auth)$ ]] && rc=0
  shopt "$was" nocasematch
  return "$rc"
}

# _dot_log_time: the time now, as a log.v1 line writes it, in REPLY.
_dot_log_time() {
  if ((BASH_VERSINFO[0] >= 5)); then
    TZ=UTC printf -v REPLY '%(%Y-%m-%dT%H:%M:%SZ)T' -1
  else
    REPLY="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  fi
}

# dot_log_record LEVEL EVENT [KEY=VALUE...]: one log.v1 line on stdout. The
# value of a key that names a secret is written as *** (metadata only).
dot_log_record() {
  local REPLY
  _dot_log_line "$@"
  printf '%s\n' "$REPLY"
}

# _dot_log_data [KEY=VALUE...]: the fields of a record, in REPLY.
_dot_log_data() {
  local data="" kv value
  for kv in "$@"; do
    [[ "$kv" == *=* ]] || kv="$kv="
    value="${kv#*=}"
    ! _dot_log_secret_key "${kv%%=*}" || value="***"
    _dot_json_quote "${kv%%=*}" && data+="${data:+,}$REPLY:"
    _dot_json_quote "$value" && data+="$REPLY"
  done
  REPLY="$data"
}

# _dot_log_line LEVEL EVENT [KEY=VALUE...]: dot_log_record in REPLY.
_dot_log_line() {
  local data now level domain event command
  _dot_log_time && now="$REPLY"
  _dot_json_quote "$1" && level="$REPLY"
  _dot_json_quote "$2" && event="$REPLY"
  _dot_log_domain && _dot_json_quote "$REPLY" && domain="$REPLY"
  _dot_json_quote "${DOT_COMMAND:-unknown}" && command="$REPLY"
  _dot_log_data "${@:3}" && data="$REPLY"
  _dot_json_quote "$DOT_TRACE_ID"
  printf -v REPLY '{"schema":"cli/log.v1","time":"%s","level":%s,"domain":%s,"event":%s,"command":%s,"trace_id":%s,"pid":%d,"data":{%s}}' \
    "$now" "$level" "$domain" "$event" "$command" "$REPLY" "$$" "$data"
}

# dot_log LEVEL EVENT [KEY=VALUE...]: append a log.v1 event to the domain's
# log; with DOTFILES_JSON_LOG=1, print it on stdout too. Never fails the
# caller: a log that cannot be written is skipped. Logs are private (0700
# dirs, 0600 files): they name working directories and commands.
dot_log() {
  _dot_log_wanted "$1" || return 0
  local REPLY record dir
  _dot_log_line "$@" && record="$REPLY"
  _dot_log_domain && dir="${XDG_STATE_HOME:-$HOME/.local/state}/dot/$REPLY"
  (
    umask 077
    [[ -d "$dir" ]] || mkdir -p "$dir" || exit 0
    printf '%s\n' "$record" >>"$dir/log.jsonl"
  ) 2>/dev/null || true
  [[ "${DOTFILES_JSON_LOG:-0}" != 1 ]] || printf '%s\n' "$record"
}

# dot_log_tail DOMAIN [COUNT] [EVENT_PREFIX]: the last COUNT (20) events of
# DOMAIN's log, those whose event starts with EVENT_PREFIX when given.
dot_log_tail() {
  local file
  file="$(dot_log_path "$1")" || return 64
  [[ -f "$file" ]] || return 0
  grep -F "\"event\":\"${3:-}" "$file" 2>/dev/null | tail -n "${2:-20}" || true
}

# _dot_log_keep CUTOFF: the records on stdin from CUTOFF on (ISO times
# compare as text; a line without a time is kept).
_dot_log_keep() {
  awk -v c="\"time\":\"$1\"" '{ i = index($0, "\"time\":\""); if (!i || substr($0, i, length(c)) >= c) print }'
}

# _dot_log_keep_dated CUTOFF: the same for the logs that are not log.v1: the
# lines on stdin whose date, near their start, is CUTOFF's day or later. A
# line without one belongs to the line above it, and goes or stays with it.
_dot_log_keep_dated() {
  awk -v c="${1%%T*}" 'BEGIN { keep = 1 }
    match(substr($0, 1, 60), /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) { keep = substr($0, RSTART, 10) >= c }
    keep'
}

# _dot_log_adopt LOG: put back the records a prune that died left in
# LOG.prune.<pid>, older than anything in LOG, so they go in front.
_dot_log_adopt() {
  local orphan pid
  for orphan in "$1".prune.*; do
    [[ -f "$orphan" ]] || continue
    pid="${orphan##*.}"
    [[ "$pid" =~ ^[0-9]+$ ]] || continue
    ! kill -0 "$pid" 2>/dev/null || continue
    { cat "$orphan" && { [[ ! -f "$1" ]] || cat "$1"; }; } >"$1.$$" && mv -f "$1.$$" "$1" && rm -f "$orphan"
  done
}

# _dot_log_prune_file LOG CUTOFF [KEEP]: keep LOG's records from CUTOFF on, as
# KEEP (_dot_log_keep) finds them. LOG is
# renamed first, so new writers start a new LOG. The first SIZE bytes are
# filtered; bytes a writer that had LOG open appended to the renamed file
# after that are kept as they are, then what went to the new LOG. Only a
# write between that join and the rename back can be lost (no portable file
# lock: macOS has no flock). A prune that dies leaves LOG.prune.<pid>, which
# the next one adopts.
_dot_log_prune_file() {
  local old="$1.prune.$$" size
  mv -f "$1" "$old" 2>/dev/null || return 0
  size="$(wc -c <"$old" | tr -d ' ')"
  if _dot_log_rebuild "$1" "$old" "$size" "$2" "${3:-_dot_log_keep}"; then
    mv -f "$1.$$" "$1"
    rm -f "$old"
  else
    _dot_log_restore "$1" "$old"
  fi
}

# _dot_log_rebuild LOG OLD SIZE CUTOFF KEEP: LOG.$$ is OLD's first SIZE bytes from
# CUTOFF on, then the rest of OLD, then what went to the new LOG.
_dot_log_rebuild() {
  head -c "$3" "$2" | "$5" "$4" >"$1.$$" || return 1
  tail -c "+$(($3 + 1))" "$2" >>"$1.$$" || return 1
  [[ ! -f "$1" ]] || cat "$1" >>"$1.$$"
}

# _dot_log_restore LOG OLD: put OLD back whole, with what went to LOG meanwhile.
_dot_log_restore() {
  rm -f "$1.$$"
  [[ ! -f "$1" ]] || cat "$1" >>"$2"
  mv -f "$2" "$1"
}

# _dot_log_cutoff DAYS: the time DAYS ago, as the logs write it. BSD date has
# -v; GNU and busybox (Alpine) read "@SECONDS", and busybox no "7 days ago".
_dot_log_cutoff() {
  [[ "$1" =~ ^[0-9]+$ ]] || return 64
  ! date -u -v"-${1}d" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || return 0
  ! date -u -d "@$(($(date +%s) - 86400 * 10#$1))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || return 0
  echo "dot log: this date understands neither -d nor -v; the logs were not pruned" >&2
  return 1
}

# dot_log_prune_dated DAYS FILE...: drop what is older than DAYS from logs that
# are not log.v1 (_dot_log_keep_dated). Holds the same lock as dot_log_prune.
dot_log_prune_dated() {
  local cutoff file
  cutoff="$(_dot_log_cutoff "$1")" || return $?
  shift
  # shellcheck source=lock.sh
  source "${BASH_SOURCE[0]%/*}/lock.sh"
  dot_lock log || return $?
  for file in "$@"; do
    [[ -f "$file" ]] || continue
    _dot_log_adopt "$file"
    _dot_log_prune_file "$file" "$cutoff" _dot_log_keep_dated
  done
}

# dot_log_prune [DAYS]: drop records older than DAYS (DOT_LOG_RETENTION_DAYS,
# else 30) from every domain's log. One prune at a time: it holds the `log`
# lock (lib/dot/lock.sh), and a second exits 75.
dot_log_prune() {
  local cutoff file
  cutoff="$(_dot_log_cutoff "${1:-${DOT_LOG_RETENTION_DAYS:-30}}")" || return $?
  # shellcheck source=lock.sh
  source "${BASH_SOURCE[0]%/*}/lock.sh"
  dot_lock log || return $?
  for file in "${XDG_STATE_HOME:-$HOME/.local/state}"/dot/*/log.jsonl; do
    [[ -f "$file" ]] || continue
    _dot_log_adopt "$file"
    _dot_log_prune_file "$file" "$cutoff"
  done
}

# Plain-text logs outside log.v1 (O6). They keep their own formats; each
# writer logs one text_log event per run naming its file (dot_log_pointer),
# so `grep '"event":"text_log"' $XDG_STATE_HOME/dot/*/log.jsonl` finds them:
#   dot/doctor/rollback.log       plugins/doctor/libexec/rollback.sh
#   dot/doctor/heal.log           plugins/doctor/libexec/heal.sh
#   dot/system/last-run.log       dot system schedule run
#   dot/ai/watch.log              the watcher's service (launchd output)
# Not yet pointed at (their writers are outside lib/dot, plugins and
# scripts/ops, or their top level is over the complexity baseline):
#   dot/config/update/last.log    scripts/ops/chezmoi-update.sh --async
#   dot/security/security-audit.log  plugins/security/libexec/enforce-policies.sh
#   dot/security/audit-bypass.log    scripts/git-hooks/pre-push

# dot_log_pointer FILE WRITER: a text_log event naming FILE and the WRITER
# that appends to it, once per process and file.
dot_log_pointer() {
  case $'\n'"${_DOT_LOG_POINTED:-}"$'\n' in *$'\n'"$1"$'\n'*) return 0 ;; esac
  _DOT_LOG_POINTED+="$1"$'\n'
  dot_log info text_log "path=$1" "writer=$2" "format=text"
}

# dot_metric NAME VALUE [UNIT]: a "metric" event (unit ms by default).
dot_metric() {
  dot_log info metric "name=$1" "value=$2" "unit=${3:-ms}"
}

# dot_metrics_summary [COUNT]: the last COUNT (20) metric events of every
# domain, oldest first (`dot doctor metric list`).
dot_metrics_summary() {
  local count="${1:-20}" files=() f
  for f in "${XDG_STATE_HOME:-$HOME/.local/state}"/dot/*/log.jsonl; do
    [[ -f "$f" ]] && files+=("$f")
  done
  if ((${#files[@]} == 0)) || ! grep -qF '"event":"metric"' "${files[@]}"; then
    echo "No metrics collected yet."
    echo "Metrics are logged to: ${XDG_STATE_HOME:-$HOME/.local/state}/dot/<domain>/log.jsonl"
    return 0
  fi
  # Stable sort on the time field (the 8th "-separated one), so records of
  # the same second keep the order they were written in.
  grep -hF '"event":"metric"' "${files[@]}" | sort -s -t'"' -k8,8 | tail -n "$count"
}

# dot_agent_session_log EVENT PROFILE [STATUS] [KEY=VALUE...]: an agent
# session event in the agent domain's log.
dot_agent_session_log() {
  local event="$1" profile="$2" status="${3:-ok}"
  shift 3 || shift $#
  DOT_LOG_DOMAIN=agent dot_log info "session_$event" "profile=$profile" "status=$status" "$@"
}

# dot_agent_session_tail [COUNT]: the last COUNT (20) agent session events.
dot_agent_session_tail() {
  local out
  out="$(dot_log_tail agent "${1:-20}" session_)"
  if [[ -z "$out" ]]; then
    echo "No agent sessions recorded yet."
    echo "Agent sessions are logged to: $(dot_log_path agent)"
    return 0
  fi
  printf '%s\n' "$out"
}

# dot_agent_checkpoint_create PROFILE [STATUS] [ARGV...]: write a checkpoint
# and print its path. Private, like the logs: it records cwd, argv and the
# agent settings; a secret in argv is masked.
dot_agent_checkpoint_create() {
  (umask 077 && _dot_agent_checkpoint_write "$@")
}

_dot_agent_checkpoint_write() {
  local profile="$1" status="${2:-ready}"
  shift 2 || true

  local checkpoint_dir checkpoint_id checkpoint_file created_at
  local argv_json='[]' MASKED
  dot_masked "$@"
  checkpoint_dir="$(dot_agent_checkpoint_dir)"
  checkpoint_id="${DOT_AGENT_CHECKPOINT_ID:-$(date -u +%Y%m%dT%H%M%SZ)-${DOT_TRACE_ID}}"
  checkpoint_file="$checkpoint_dir/${checkpoint_id}.json"
  created_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  mkdir -p "$checkpoint_dir" 2>/dev/null || return 0

  if [[ "$#" -gt 0 ]] && command -v jq >/dev/null 2>&1; then
    # Each word as it is: one can hold a newline.
    argv_json="$(jq -cn '$ARGS.positional' --args -- "${MASKED[@]}")"
  fi

  if command -v jq >/dev/null 2>&1; then
    jq -n \
      --arg id "$checkpoint_id" \
      --arg time "$created_at" \
      --arg profile "$profile" \
      --arg status "$status" \
      --arg trace_id "$DOT_TRACE_ID" \
      --arg command "${DOT_COMMAND:-unknown}" \
      --arg cwd "$(pwd)" \
      --arg approval "${DOT_AGENT_APPROVAL:-}" \
      --arg filesystem "${DOT_AGENT_FILESYSTEM:-}" \
      --arg network "${DOT_AGENT_NETWORK:-}" \
      --arg mcp_profile "${DOT_AGENT_MCP_PROFILE:-}" \
      --arg max_steps "${DOT_AGENT_MAX_STEPS:-}" \
      --arg sandbox "${DOT_AGENT_SANDBOX_USED:-}" \
      --argjson argv "$argv_json" \
      '{
        id: $id,
        created_at: $time,
        profile: $profile,
        status: $status,
        trace_id: $trace_id,
        command: $command,
        cwd: $cwd,
        argv: $argv,
        env: {
          approval: $approval,
          filesystem: $filesystem,
          network: $network,
          mcp_profile: $mcp_profile,
          max_steps: $max_steps,
          sandbox: $sandbox
        }
      }' >"$checkpoint_file"
  else
    printf '{"id":%s,"created_at":%s,"profile":%s,"status":%s,"trace_id":%s,"command":%s}\n' \
      "$(_dot_json_str "$checkpoint_id")" "$(_dot_json_str "$created_at")" "$(_dot_json_str "$profile")" \
      "$(_dot_json_str "$status")" "$(_dot_json_str "$DOT_TRACE_ID")" "$(_dot_json_str "${DOT_COMMAND:-unknown}")" >"$checkpoint_file"
  fi

  printf '%s\n' "$checkpoint_file"
}

# Convenience wrappers for human-readable log output.
# Source this file and call log_info/log_warn/log_error/log_success instead of
# ui_info/ui_warn/ui_err/ui_ok when the caller prefers semantic log names.
# log_info <text...> — ui_info with all arguments as one label.
log_info() { ui_info "$*"; }
# log_warn <text...> — ui_warn with all arguments as one label.
log_warn() { ui_warn "$*"; }
# log_error <text...> — ui_err with all arguments as one label.
log_error() { ui_err "$*"; }
# log_success <text...> — ui_ok with all arguments as one label.
log_success() { ui_ok "$*"; }

# dot_agent_checkpoint_tail [count] — print the last COUNT checkpoints (20) by file name.
dot_agent_checkpoint_tail() {
  local count="${1:-20}"
  local checkpoint_dir file
  checkpoint_dir="$(dot_agent_checkpoint_dir)"
  [[ -d "$checkpoint_dir" ]] || return 0
  find "$checkpoint_dir" -maxdepth 1 -type f -name '*.json' | sort | tail -n "$count" | while IFS= read -r file; do
    [[ -n "$file" ]] || continue
    cat "$file"
  done
}
