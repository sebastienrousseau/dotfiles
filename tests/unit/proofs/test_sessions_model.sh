#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2154
# proofs/Dotfiles/Sessions.lean says which session a name selects, which are
# stopped, forgotten and started again. Here `dot session` and the runtime it
# is on answer the same questions, on a herdr-core and a tmux of this test's
# own: no real terminal is started, stopped or typed into.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-sessions.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 WORK
export DOT_HC="$WORK/hc" DOT_TMUX="$WORK/tmux"
unset TMUX TMUX_PANE DOT_RUNTIME
RECORDS="$XDG_STATE_HOME/dot/session/saved"
mkdir -p "$HOME" "$RECORDS" "$WORK/folder"

# Both runtimes read what is live from $WORK/live (none: they do not say),
# end a session when $WORK/ends is there, and note what they are asked.
cat >"$WORK/hc" <<'EOF'
#!/bin/sh
case "$1" in
  ls)
    [ -e "$WORK/live" ] || exit 1
    printf '{"terminals":['
    sep=""
    for name in $(cat "$WORK/live"); do printf '%s{"name":"%s"}' "$sep" "$name" && sep=","; done
    echo ']}'
    ;;
  kill) [ -e "$WORK/ends" ] && echo "=$2:" >>"$WORK/ended" ;;
  run) echo "$4" >>"$WORK/started" ;;
esac
EOF
cat >"$WORK/tmux" <<'EOF'
#!/bin/sh
case "$1" in
  list-sessions)
    [ -e "$WORK/live" ] || { echo "lost server" >&2 && exit 1; }
    [ -s "$WORK/live" ] || { echo "no server running on /nowhere" >&2 && exit 1; }
    tr ' ' '\n' <"$WORK/live"
    ;;
  kill-session) [ -e "$WORK/ends" ] && echo "$3" >>"$WORK/ended" ;;
  new-session) echo "$4" >>"$WORK/started" ;;
  list-panes) [ -z "${NO_PANE:-}" ] && echo "$3" >>"$WORK/asked" && echo "1 %7" ;;
  send-keys) echo "$3" >>"$WORK/typed" ;;
esac
EOF
chmod +x "${WORK:?}/hc" "${WORK:?}/tmux"

source "$REPO_ROOT/lib/dot/sdk.sh"
source "$REPO_ROOT/lib/dot/agent-runtime.sh"
source "$REPO_ROOT/plugins/session/libexec/saved.sh"
set +e

session() { bash "$REPO_ROOT/plugins/session/dot-session" "$@" 2>&1 </dev/null; }
notes() { rm -f "$WORK"/{started,ended,asked,typed}; }
# live NAMES: what the runtimes say; "?" is that they do not.
live() { if [[ "$1" == "?" ]]; then rm -f "$WORK/live"; else printf '%s' "$1" >"$WORK/live"; fi; }
# saved [NAMES]: make these the ones that are saved, or say which are.
saved() {
  local name
  if [[ $# -eq 0 ]]; then
    find "$RECORDS" -type f ! -name '.*' | sed 's|.*/||' | sort | paste -sd ' ' -
    return
  fi
  rm -rf "${RECORDS:?}" && mkdir -p "$RECORDS"
  for name in $1; do printf '%s\0' "$WORK/folder" sleep 1 >"$RECORDS/$name"; done
}

name_row() {
  local target=refused
  notes
  dot_rt_send tmux "$1" text >/dev/null 2>&1 && target="$(cat "$WORK/asked")"
  printf '%s\t%s\t%s\n' "$1" "$(dot_rt_name_ok "$1" && echo yes || echo no)" "$target"
}
test_start "a_name_selects_the_session_the_model_says"
# What [a-z] holds is the locale's; one that is not installed is C.
for LC_ALL in C en_US.UTF-8; do
  export LC_ALL
  proof_replay session-names name_row
done 2>/dev/null
unset LC_ALL
notes
NO_PANE=1 dot_rt_send tmux web text >/dev/null 2>&1
assert_equals "1|no" "$?|$([[ -e "$WORK/typed" ]] && echo yes || echo no)" "a session without a pane: nothing is typed elsewhere"
: >"$WORK/ends"
dot_rt_stop tmux "" >/dev/null 2>&1
assert_equals "1|no" "$?|$([[ -e "$WORK/ended" ]] && echo yes || echo no)" "and no name stops nothing"

source "$REPO_ROOT/plugins/ai/libexec/ai/runtime.sh"
send_row() {
  local target=refused
  notes
  DOT_RUNTIME=tmux cmd_ai_send "$1" some text >/dev/null 2>&1 && target="$(cat "$WORK/asked")"
  printf '%s\t%s\t%s\n' "$1" "$(dot_rt_name_ok "$1" && echo yes || echo no)" "$target"
}
test_start "dot_ai_send_types_into_the_session_the_model_says"
proof_replay session-names send_row

free_row() {
  live "$1"
  printf '%s\t%s\n' "$1" "$(dot_rt_free_name tmux claude)"
}
test_start "an_agent_gets_the_name_the_model_says"
proof_replay session-free free_row

# words TEXT: set WORDS to its words, a | between them, D for a folder.
words() {
  local rest="$1|" word
  WORDS=()
  [[ -n "$1" ]] || return 0
  while [[ -n "$rest" ]]; do
    word="${rest%%|*}" rest="${rest#*|}"
    [[ "$word" != D ]] || word="$WORK/folder"
    WORDS+=("$word")
  done
}
joined() {
  local out="" word
  for word in "$@"; do out+="|$word"; done
  printf '%s' "${out#|}"
}
args_row() {
  local folder=usage command=-
  words "$1"
  saved ""
  if (cd "$HOME" && session new web ${WORDS[@]+"${WORDS[@]}"}) >/dev/null; then
    _saved_read web
    case "${SAVED[0]}" in "$HOME") folder=none ;; "$WORK/folder") folder=D ;; *) folder="${SAVED[0]}" ;; esac
    command="$(joined ${SAVED[@]+"${SAVED[@]:1}"})"
  fi
  printf '%s\t%s\t%s\n' "$1" "$folder" "$command"
}
test_start "a_new_session_is_saved_as_the_model_says"
for DOT_RUNTIME in hc tmux; do
  export DOT_RUNTIME
  proof_replay session-args args_row
done

file_row() {
  printf '%s' "$1" | tr 0 '\000' >"$RECORDS/web"
  _saved_read web
  printf '%s\t%s\n' "$1" "$(joined ${SAVED[@]+"${SAVED[@]}"})"
}
test_start "a_record_is_read_as_the_model_reads_it"
proof_replay session-files file_row

stop_row() {
  local out rc=0 said
  live "$2"
  saved "$3"
  if [[ "$1" == yes ]]; then : >"$WORK/ends"; else rm -f "$WORK/ends"; fi
  notes
  out="$(session stop web)" || rc=$?
  case "$rc:$out" in
    0:*"had ended"*) said="had ended" ;;
    0:) said=stopped ;;
    *"did not say"*) said=unknown ;;
    0:*) said="$out" ;;
    *) said=failed ;;
  esac
  [[ "$said" != stopped || "$(cat "$WORK/ended")" == "=web:" ]] || said="stopped $(cat "$WORK/ended")"
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$said" "$(saved)"
}
restore_row() {
  local -a flags=()
  local out
  live "$2"
  saved "$3"
  notes
  [[ "$4" == no ]] || flags+=(--dry-run)
  [[ "$5" == no ]] || flags+=(--yes)
  : >"$WORK/started"
  if session restore ${1:+"$1"} ${flags[@]+"${flags[@]}"} >/dev/null; then
    out="$(paste -sd ' ' - <"$WORK/started")"
  else
    out=refused
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$out"
}
for DOT_RUNTIME in hc tmux; do
  test_start "stop_forgets_what_the_model_forgets_on_$DOT_RUNTIME"
  proof_replay session-stop stop_row
  test_start "restore_starts_what_the_model_starts_on_$DOT_RUNTIME"
  proof_replay session-restore restore_row
done

# On a full disk what is left of a command is another command.
test_start "a_command_is_saved_whole_or_not_at_all"
saved ""
printf() { builtin printf "${@:1:2}" && return 1; }
saved_keep web "$WORK/folder" sleep 1
unset -f printf
assert_equals "" "$(ls -A "$RECORDS")" "nothing is left of one that could not be written"

print_summary
