#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot cli hook run [--agent <id>] [<payload>] — receive one agent hook event;
# dot cli hook [status] [--json] — each agent session's last state.
#
# An agent's hook (Claude Code, Gemini CLI, Codex) runs this with its JSON
# payload on stdin, or, as Codex's notify does, as the last argument. The
# event becomes the agent's normalised state (agent-event.v1,
# schemas/cli/agent-event.v1.schema.json):
#
#   UserPromptSubmit, BeforeAgent, PreToolUse, PostToolUse   running
#   PermissionRequest, Notification, Elicitation            blocked
#   Stop, AfterAgent, SessionStart, idle_prompt, agent-turn-complete  idle
#   StopFailure                                              error
#   SessionEnd                                               gone
#
# It writes the last state to $XDG_STATE_HOME/dot/cli/agents/<agent>/<session>.json,
# so dot session works with no monitor running, and sends the record as a
# datagram to $XDG_RUNTIME_DIR/dot/agent-events.sock ($TMPDIR on macOS) when
# a socket of this user's listens there (dot top), giving up after 50 ms.
# Inside herdr ($HC_TERMINAL_ID) it also tells the agent's terminal the
# state as an OSC 7501 record (Program Status Protocol), for agents that do
# not report their own: Codex and Gemini CLI.
# Inside tmux the record also names the agent's pane ($TMUX_PANE).
# Metadata only: the prompt, tool input and output in the payload are never
# read into the record.
#
# A hook must not get in the agent's way: this prints nothing (Claude Code
# adds a UserPromptSubmit hook's stdout to the prompt), except {} for Gemini
# CLI, which reads it as JSON, and always exits 0.

set -uo pipefail

# The hook runs on every prompt, tool call and stop of every agent, so the
# event path forks only jq (once), mv, and perl when a listener is there:
# the fields come from one jq call, the time from printf, and the record is
# built in place (inside herdr, one ps finds the agent's terminal). tools/ci/hook-bench.sh holds it to its
# p95 budget.

# _hook_clean TEXT: TEXT in REPLY without control characters, those of two
# bytes included: an agent can write the files this reads, and what they say
# goes to the terminal.
_hook_clean() {
  local LC_ALL=C
  REPLY="${1//[[:cntrl:]]/}"
  REPLY="${REPLY//$'\302'[$'\200'-$'\237']/}"
}

# _hook_field JSON NAME: the string value of top-level key NAME, clean; empty
# when absent. jq when installed; else the first "NAME": "value" pair.
_hook_field() {
  local REPLY
  _hook_clean "$1"
  if command -v jq >/dev/null 2>&1; then
    REPLY="$(jq -r --arg k "$2" '.[$k] // empty | strings' <<<"$REPLY" 2>/dev/null)"
  else
    REPLY="$(sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p" <<<"$REPLY" | head -n 1)"
  fi
  _hook_clean "$REPLY"
  printf '%s\n' "$REPLY"
}

# _hook_fields JSON: sets H_EVENT, H_SESSION, H_NTYPE and H_CWD from the
# payload, each empty unless a string, control characters dropped. Event
# and session take the first set of hook_event_name/type and
# session_id/thread-id (Codex names them so). One jq call; without jq, one
# sed per field.
_hook_fields() {
  local out sep=$'\037'
  if command -v jq >/dev/null 2>&1; then
    out="$(jq -r 'def s: if type == "string" then gsub("[[:cntrl:]]"; "") else "" end;
      def pick(a; b): (a | s) as $v | if $v == "" then b | s else $v end;
      [pick(.hook_event_name; .type), pick(.session_id; ."thread-id"), (.notification_type | s), (.cwd | s)]
      | join("\u001f")' <<<"$1" 2>/dev/null)"
    IFS="$sep" read -r H_EVENT H_SESSION H_NTYPE H_CWD <<<"$out"
  else
    H_EVENT="$(_hook_first "$1" hook_event_name type)"
    H_SESSION="$(_hook_first "$1" session_id thread-id)"
    H_NTYPE="$(_hook_field "$1" notification_type)"
    H_CWD="$(_hook_field "$1" cwd)"
    H_EVENT="${H_EVENT//[[:cntrl:]]/}" H_SESSION="${H_SESSION//[[:cntrl:]]/}"
    H_NTYPE="${H_NTYPE//[[:cntrl:]]/}" H_CWD="${H_CWD//[[:cntrl:]]/}"
  fi
}

# _hook_state EVENT NOTIFICATION_TYPE: sets H_STATE, the normalised state;
# empty for an event that says nothing about it.
_hook_state() {
  case "$1" in
    UserPromptSubmit | BeforeAgent | PreToolUse | PostToolUse) H_STATE=running ;;
    Notification) if [[ "$2" == idle_prompt ]]; then H_STATE=idle; else H_STATE=blocked; fi ;;
    PermissionRequest | Elicitation) H_STATE=blocked ;;
    Stop | AfterAgent | SessionStart | agent-turn-complete) H_STATE=idle ;;
    StopFailure) H_STATE=error ;;
    SessionEnd) H_STATE=gone ;;
    *) H_STATE="" ;;
  esac
}

# _hook_json_str VAR TEXT: sets VAR to TEXT as a JSON string (quotes and
# backslashes escaped; the caller has dropped control characters).
_hook_json_str() {
  local s="${2//\\/\\\\}"
  printf -v "$1" '"%s"' "${s//\"/\\\"}"
}

# _hook_now: sets H_NOW to the UTC time, from printf where bash has %()T
# (4.2+), else date (macOS /bin/bash 3.2).
_hook_now() {
  if ((BASH_VERSINFO[0] > 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] >= 2))); then # mutation: ignore only bash 3.2 tells, and there the hook writes no record, which the tests on macOS see
    TZ=UTC0 printf -v H_NOW '%(%Y-%m-%dT%H:%M:%SZ)T' -1
  else
    H_NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  fi
}

# _hook_send SOCKET RECORD: one datagram, best effort, 50 ms at most, and
# only to a socket this user owns.
_hook_send() {
  [[ -S "$1" && -O "$1" ]] || return 0
  command -v perl >/dev/null 2>&1 || return 0
  perl -MIO::Socket::UNIX -MSocket -MTime::HiRes=alarm -e '
    $SIG{ALRM} = sub { exit 0 }; alarm(0.05);
    my $s = IO::Socket::UNIX->new(Type => SOCK_DGRAM, Peer => $ARGV[0]) or exit 0;
    $s->send($ARGV[1]);' "$1" "$2" 2>/dev/null || true
}

# _hook_osc: sets H_OSC, H_STATE (and H_EVENT) as an OSC 7501 state:
# stops are done, and blocked says whether on a permission or a question.
_hook_osc() {
  case "$H_STATE:$H_EVENT" in
    running:*) H_OSC=working ;;
    blocked:PermissionRequest) H_OSC=blocked:kind=permission ;;
    blocked:*) H_OSC=blocked:kind=question ;;
    idle:SessionStart | idle:Notification) H_OSC=idle ;;
    idle:*) H_OSC="done" ;;
    gone:*) H_OSC=clear ;;
    *) H_OSC="$H_STATE" ;;
  esac
}

# _hook_tty: sets H_TTY to the agent's terminal, empty when none of this
# user's is found: /dev/tty when the hook has one (Codex's notify), else the
# nearest ancestor's (Claude Code and Gemini CLI start hooks in a session of
# their own). One ps for the whole walk; bash 3.2 has no assoc arrays, so
# pids index sparse arrays.
_hook_tty() {
  local pid ppid tty p="$PPID" n
  local -a up=() tt=()
  H_TTY=/dev/tty
  { : >/dev/tty; } 2>/dev/null && return
  H_TTY=""
  while read -r pid ppid tty; do
    up[pid]="$ppid" tt[pid]="$tty"
  done < <(ps -A -o pid= -o ppid= -o tty= 2>/dev/null)
  for ((n = 0; n < 16 && p > 1; n++)); do
    tty="${tt[p]:-?}"
    [[ "$tty" == \?* ]] || break
    p="${up[p]:-0}"
  done
  [[ "$tty" != \?* && -O "/dev/$tty" && -w "/dev/$tty" ]] && H_TTY="/dev/$tty"
}

# _hook_report AGENT: tell a Program Status Protocol terminal (herdr, which
# sets $HC_TERMINAL_ID; another with DOT_HOOK_OSC7501=1, none with =0) the
# agent's state as OSC 7501, in the form herdr-core's status.rs encodes.
# Claude Code 2.1.295+ reports its own, so it gets no second record.
_hook_report() {
  local on="${DOT_HOOK_OSC7501:-}"
  [[ -n "$on" || -z "${HC_TERMINAL_ID:-}" ]] || on=1
  [[ "$on" == 1 && "$1" != claude ]] || return
  _hook_osc
  _hook_tty
  [[ -z "$H_TTY" ]] || printf '\033]7501;state=%s:app=%s\033\134' "$H_OSC" "$1" 2>/dev/null >"$H_TTY"
}

# _hook_payload ARG...: sets H_PAYLOAD, the last argument (Codex notify) or
# stdin (Claude Code, Gemini CLI); at most 2 s waiting on stdin.
_hook_payload() {
  H_PAYLOAD=""
  if [[ $# -gt 0 ]]; then
    H_PAYLOAD="${!#}"
  elif [[ ! -t 0 ]]; then
    IFS= read -r -d '' -t 2 H_PAYLOAD || true
  fi
}

# _hook_first JSON NAME...: the first of those fields that is set.
_hook_first() {
  local json="$1" name value
  shift
  for name in "$@"; do
    value="$(_hook_field "$json" "$name")"
    [[ -z "$value" ]] || break
  done
  printf '%s' "$value"
}

# _hook_ids_ok AGENT SESSION: both become a path, so a plain id only.
_hook_ids_ok() {
  [[ "$1" =~ ^[a-z][a-z0-9-]{0,31}$ ]] || return 1
  [[ "$2" =~ ^[A-Za-z0-9._-]{1,128}$ && "$2" != .* ]]
}

# _hook_write AGENT SESSION RECORD: replace the session's state file
# (private: hook_main sets umask 077), making its directory only when it is
# missing.
_hook_write() {
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/dot/cli/agents/$1"
  [[ -d "$dir" ]] || mkdir -p "$dir" 2>/dev/null || return 0
  { printf '%s\n' "$3" >"$dir/$2.json.$$" && mv -f "$dir/$2.json.$$" "$dir/$2.json"; } 2>/dev/null ||
    rm -f "$dir/$2.json.$$" 2>/dev/null
}

# _hook_mark: the state on the tmux session the agent runs in (@dot_state),
# where the bar and tmux-sessionizer read it without starting a program.
_hook_mark() {
  [[ -n "${TMUX:-}" && "${TMUX_PANE:-}" =~ ^%[0-9]+$ ]] || return 0
  tmux set-option -q -t "$TMUX_PANE" @dot_state "$H_STATE" 2>/dev/null || return 0
}

hook_main() {
  local agent=claude record event cwd dir
  if [[ "${1:-}" == --agent ]]; then
    agent="${2:-}"
    shift 2 || return 0
  fi
  umask 077
  _hook_payload "$@"
  _hook_fields "$H_PAYLOAD"
  _hook_state "$H_EVENT" "$H_NTYPE"
  [[ -n "$H_STATE" ]] && _hook_ids_ok "$agent" "$H_SESSION" || return 0
  _hook_now
  _hook_json_str event "$H_EVENT"
  _hook_json_str cwd "$H_CWD"
  record="{\"schema\":\"cli/agent-event.v1\",\"time\":\"$H_NOW\",\"agent\":\"$agent\",\"session\":\"$H_SESSION\",\"state\":\"$H_STATE\",\"event\":$event,\"cwd\":$cwd"
  # Inside tmux, the agent's pane: dot ai wait follows an agent it started
  # in a tmux session by it.
  [[ ! "${TMUX_PANE:-}" =~ ^%[0-9]+$ ]] || record+=",\"pane\":\"$TMUX_PANE\""
  record+="}"
  _hook_write "$agent" "$H_SESSION" "$record"
  _hook_mark
  _hook_report "$agent"
  # A per-user runtime dir only: a shared /tmp would let another user listen.
  dir="${XDG_RUNTIME_DIR:-${TMPDIR:-}}"
  [[ -z "$dir" ]] || _hook_send "${dir%/}/dot/agent-events.sock" "$record"
}

# _hook_cutoff: sets H_CUT to the time 24 hours ago as the records write
# it, so a string comparison finds the older ones: printf where bash has
# $EPOCHSECONDS (5.0+), else GNU date, else BSD date (macOS /bin/bash 3.2).
_hook_cutoff() {
  if [[ -n "${EPOCHSECONDS:-}" ]]; then
    TZ=UTC0 printf -v H_CUT '%(%Y-%m-%dT%H:%M:%SZ)T' "$((EPOCHSECONDS - 86400))"
  else
    H_CUT="$(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-24H +%Y-%m-%dT%H:%M:%SZ)"
  fi
}

# _hook_status_files [LIVE]: sets H_FILES to the sessions' state files;
# with LIVE set, only sessions that are not gone and were heard from in
# the last 24 hours. H_UNREAD is 1 when a record could not be read.
_hook_status_files() {
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/dot/cli/agents" f rec
  H_FILES=() H_UNREAD=0
  [[ -z "${1:-}" ]] || _hook_cutoff
  for f in "$dir"/*/*.json; do
    [[ -f "$f" ]] || continue
    if [[ ! -r "$f" ]]; then
      echo "dot cli hook status: cannot read $f" >&2
      H_UNREAD=1
      continue
    fi
    if [[ -n "${1:-}" ]]; then
      rec="$(cat "$f")"
      [[ "$(_hook_field "$rec" state)" != gone && ! "$(_hook_field "$rec" time)" < "$H_CUT" ]] || continue
    fi
    H_FILES+=("$f")
  done
}

# _hook_cost COSTS KEY: the cost of agent/session KEY from COSTS (key<TAB>usd
# lines, as dot-ai-tui cost --by session --tsv prints them), as $0.00; - when
# it is not there.
_hook_cost() {
  awk -F'\t' -v k="$2" '$1 == k { printf "$%.2f", $2; found = 1; exit } END { if (!found) printf "-" }' "$1" 2>/dev/null ||
    printf -- '-'
}

# _hook_status_table [COSTS]: the sessions in H_FILES as a table, newest
# first; with COSTS, a COST column.
_hook_status_table() {
  local f rec agent session cost=""
  if [[ -n "${1:-}" ]]; then
    printf '%-10s %-8s %-20s %-8s %s\n' AGENT STATE TIME COST SESSION
  else
    printf '%-10s %-8s %-20s %s\n' AGENT STATE TIME SESSION
  fi
  for f in "${H_FILES[@]}"; do
    rec="$(cat "$f")"
    agent="$(_hook_field "$rec" agent)" session="$(_hook_field "$rec" session)"
    [[ -z "${1:-}" ]] || cost="$(printf '%-8s ' "$(_hook_cost "$1" "$agent/$session")")"
    printf '%s\t%-10s %-8s %-20s %s%s\n' "$(_hook_field "$rec" time)" "$agent" \
      "$(_hook_field "$rec" state)" "$(_hook_field "$rec" time)" "$cost" "$session"
  done | sort -r | cut -f2-
}

# hook_status [--json] [--live] [--costs FILE]: each agent session's last
# state (dot cli hook status; dot ai status adds --live and its costs),
# newest first; --json prints the records, one per line, and nothing when
# there are none.
hook_status() {
  local json="" live="" costs="" f REPLY
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json) json=1 ;;
      --live) live=1 ;;
      --costs)
        costs="${2:-}"
        shift
        ;;
    esac
    shift
  done
  _hook_status_files "$live"
  if ((${#H_FILES[@]} == 0)); then
    [[ -n "$json" ]] && return "$H_UNREAD"
    if [[ -n "$live" ]]; then
      echo "No agent sessions in the last 24 hours."
    else
      echo "No agent events recorded yet: an agent's hooks report them with 'dot cli hook run'."
    fi
    return "$H_UNREAD"
  fi
  if [[ -n "$json" ]]; then
    for f in "${H_FILES[@]}"; do
      _hook_clean "$(cat "$f")"
      printf '%s\n' "$REPLY"
    done
  else
    _hook_status_table "$costs"
  fi
  return "$H_UNREAD"
}

if [[ "${1:-}" == --status ]]; then
  hook_status "${@:2}"
  exit
fi
hook_main "$@" >/dev/null 2>&1
# Gemini CLI reads a hook's stdout as JSON: {} says "nothing to change".
[[ "${1:-} ${2:-}" != "--agent gemini" ]] || printf '{}\n'
exit 0
