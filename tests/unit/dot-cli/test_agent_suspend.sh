#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# dot agent suspend and resume (plugins/agent/libexec/incident.sh) on stand-in
# agents this test starts. The real agents of whoever runs the test must never
# be reached, so the `ps` in front of the real one shows only processes below
# the test's own: what is not listed cannot be signalled.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-suspend.XXXXXX")" && pwd -P)"
REAL_PS="$(command -v ps)"
export WORK REAL_PS
: >"$WORK/roots"
: >"$WORK/names"

# below [PID]: every process at or below PID, or those in roots.
below() {
  "$REAL_PS" -A -o pid= -o ppid= | awk -v roots="${1:-$(tr '\n' ' ' <"$WORK/roots")}" '
    BEGIN { n = split(roots, q, " ") }
    { kids[$2] = kids[$2] " " $1; there[$1] = 1 }
    END { for (i = 1; i <= n; i++) { if (q[i] in there) print q[i]; k = split(kids[q[i]], c, " "); for (j = 1; j <= k; j++) q[++n] = c[j] } }'
}
cleanup() {
  local pid
  # Twice: one may start another as it is ended.
  for _ in 1 2; do for pid in $(below); do kill -KILL "$pid" 2>/dev/null; done; done
  rm -rf "${WORK:?}"
}
trap cleanup EXIT

H="$WORK/home" S="$WORK/state"
mkdir -p "$H/.config/dotfiles" "$S" "$WORK/stubs" "$WORK/agents" "$WORK/project"
printf 'schema = "ai-policy.v1"\ndefault_mode = "ask"\n[mode.ask]\ntools = ["read"]\n' >"$H/.config/dotfiles/ai-policy.toml"

# The ps the command sees. names gives a process the name Linux would (macOS
# shows a script's interpreter), and args_of its arguments.
{
  printf '#!/bin/bash\n'
  declare -f below
  cat <<'EOF'
case " $* " in
  *" -A "* | *" args= "*) ;;
  *) exec "$REAL_PS" "$@" ;; # one process's start time, asked by its PID
esac
{ below; echo --; cat "$WORK/names"; echo --; "$REAL_PS" "$@"; } | awk -v args="$*" '
  $0 == "--" { part++; next }
  !part { mine[$1] = 1; next }
  part == 1 { name[$1] = $2; next }
  $1 in mine {
    if (args ~ /comm=/ && ($1 in name)) print $1, $2, $3, $4, $5, $6, $7, $8, $9, name[$1]
    else print
  }'
EOF
} >"$WORK/stubs/ps"

# worker FILE: count in FILE for two minutes at most.
cat >"$WORK/agents/worker" <<'EOF'
#!/bin/bash
for ((i = 0; i < 2400; i++)); do echo "$i" >"$1"; sleep 0.05; done
EOF
# An agent: a worker of its own, and one below that.
cat >"$WORK/agents/agent" <<'EOF'
#!/bin/bash
"$WORK/agents/worker" "$1.own" &
(
  "$WORK/agents/worker" "$1.below" &
  wait
) &
wait
EOF
chmod +x "$WORK/stubs/ps" "$WORK/agents/worker" "$WORK/agents/agent"

# start NAME FILE [ARG...]: a stand-in for NAME, in the project folder. Its
# PID is in STARTED.
start() {
  local name="$1"
  shift
  (cd "$WORK/project" && SECRET_KEY=planted-in-env exec "$WORK/agents/agent" "$@") >/dev/null 2>&1 &
  STARTED=$!
  disown "$STARTED"
  echo "$STARTED" >>"$WORK/roots"
  echo "$STARTED $name" >>"$WORK/names"
  for _ in $(seq 100); do
    [[ ! -s "$1.own" || ! -s "$1.below" ]] || return 0
    sleep 0.05
  done
}

agent() {
  RC=0
  OUT="$(env HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$S" XDG_CACHE_HOME="$WORK/cache" \
    XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$WORK" ZDOTDIR="$H" NO_COLOR=1 PATH="$WORK/stubs:$PATH" \
    bash "$REPO_ROOT/bin/dot" agent "$@" 2>&1 </dev/null)" || RC=$?
}

# states PID: how many processes at or below PID are in each state, by its
# first letter, without those that have ended (Z).
states() { "$REAL_PS" -o stat= -p "$(below "$1" | paste -sd, -)" | cut -c1 | grep -v Z | sort | uniq -c | tr -d ' \n'; }
all_stopped() { assert_true "[[ '$(states "$1")' =~ ^[0-9]+T$ ]]" "$2: $(states "$1")"; }
# counts FILE: whether the worker writing it goes on.
counts() {
  local before
  before="$(cat "$1")"
  sleep 0.4
  [[ "$before" == "$(cat "$1")" ]] && echo still || echo going
}
# goes_on FILE: the same, for one that should. It has ten seconds to show it:
# on a busy machine a worker can take longer than 0.4 for its next number.
goes_on() {
  for _ in $(seq 25); do [[ "$(counts "$1")" == still ]] || { echo going && return; }; done
  echo still
}
incidents() { find "$S/dot/agent/incidents" -name incident.json 2>/dev/null | wc -l | tr -d ' '; }
latest() { find "$S/dot/agent/incidents" -name incident.json | sort | tail -n 1; }

test_start "nothing_runs_so_nothing_is_paused"
agent suspend --all
assert_equals "0|0" "$RC|$(incidents)" "exit 0 and no evidence"
assert_contains "none running" "$OUT" "it says so"

start claude "$WORK/one" prompt-planted-in-arguments
ONE=$STARTED
start codex "$WORK/two"
TWO=$STARTED
start editor "$WORK/other" # not an agent
OTHER=$STARTED

test_start "a_dry_run_lists_the_agents_and_stops_nothing"
agent suspend --all --dry-run
assert_equals "0|0|going" "$RC|$(incidents)|$(goes_on "$WORK/one.own")" "all go on"
assert_contains "claude $ONE" "$OUT" "the first agent"
assert_contains "codex $TWO" "$OUT" "the second"
assert_contains "in $WORK/project" "$OUT" "where it works"
assert_not_contains "$OTHER" "$OUT" "a program that is no agent"

test_start "words_that_name_no_agent_pause_nothing"
agent suspend
assert_equals "64" "$RC" "no agent named, and no --all"
agent suspend --all claude
assert_equals "64" "$RC" "both"
agent suspend claude "$OTHER"
assert_equals "1|going" "$RC|$(goes_on "$WORK/one.own")" "one of the two is no agent, so neither is paused"
assert_contains "no such agent" "$OUT" "it says so"

test_start "suspend_by_name_stops_that_agent_and_all_below_it"
agent suspend claude
assert_equals "0" "$RC" "exit 0: $OUT"
all_stopped "$ONE" "every process below it is stopped"
assert_equals "still|still" "$(counts "$WORK/one.own")|$(counts "$WORK/one.below")" "its workers stand still"
assert_equals "going|going" "$(goes_on "$WORK/two.own")|$(goes_on "$WORK/other.own")" "the other agent and the other program go on"

test_start "the_evidence_is_private_and_holds_no_secret"
FILE="$(latest)" DIR="$(dirname "$(latest)")"
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
assert_equals "700|600|600" "$(mode "$DIR")|$(mode "$FILE")|$(mode "$DIR/ai-policy.toml")" "modes"
assert_equals "claude|$ONE|$WORK/project|null|ask|off" \
  "$(jq -r '[.agents[0].agent, .agents[0].pid, .agents[0].cwd, (.agents[0].resumed | tostring), .mode, .sandbox_default] | join("|")' "$FILE")" "what, where and under which mode"
assert_equals "$( (shasum -a 256 "$H/.config/dotfiles/ai-policy.toml" 2>/dev/null || sha256sum "$H/.config/dotfiles/ai-policy.toml") | cut -d' ' -f1)" "$(jq -r .policy_sha256 "$FILE")" "the policy in force"
assert_true "[[ $(jq '.agents[0].processes | length' "$FILE") -ge 4 ]]" "the processes below it are listed"
assert_equals "" "$(grep -rl planted "$S" || true)" "no argument and no variable is in the state folder"
if python3 -c 'import jsonschema' 2>/dev/null; then
  RC=0
  python3 -c 'import json, sys
from jsonschema import Draft202012Validator
Draft202012Validator(json.load(open(sys.argv[1]))).validate(json.load(open(sys.argv[2])))' \
    "$REPO_ROOT/schemas/cli/agent-incident.v1.schema.json" "$FILE" || RC=$?
  assert_equals "0" "$RC" "it validates"
else
  echo "  jsonschema not installed: schema check skipped"
fi

test_start "suspend_again_changes_nothing"
agent suspend "$ONE"
assert_equals "0|1" "$RC|$(incidents)" "no second incident for the same pause"
assert_contains "paused already" "$OUT" "it says so"

test_start "resume_lets_it_go_on_once"
agent resume claude "$ONE" --dry-run
assert_equals "0|still|1" "$RC|$(counts "$WORK/one.own")|$(grep -c "claude $ONE" <<<"$OUT")" "a dry run wakes nothing, and names an agent once"
agent resume
assert_equals "0|going|going" "$RC|$(goes_on "$WORK/one.own")|$(goes_on "$WORK/one.below")" "both workers count again"
# The agent, its shell and two workers go on; a worker's short sleep may have
# ended just before its turn to be paused.
read -r on ended <<<"$(sed -nE 's/.*going on: (-?[0-9]+), ended since: (-?[0-9]+).*/\1 \2/p' <<<"$OUT")"
assert_true "[[ '$on' -ge 4 && '$ended' -ge 0 && $((on + ended)) == $(jq '.agents[0].processes | length' "$FILE") ]]" "it says how many go on ($on) and how many ended ($ended)"
assert_equals "string" "$(jq -r '.agents[0].resumed | type' "$FILE")" "the evidence says when"
agent resume
assert_equals "0" "$RC" "nothing left"
assert_contains "no such agent was paused" "$OUT" "and it says so"
agent resume claude
assert_equals "1" "$RC" "an agent named, and not paused, is a failure"

test_start "a_process_stopped_before_stays_stopped"
WORKER="$("$REAL_PS" -A -o pid= -o ppid= | awk -v p="$TWO" '$2 == p { print $1; exit }')"
kill -STOP "$WORKER"
agent suspend --all
assert_equals "0" "$RC" "both are paused"
all_stopped "$ONE" "the first"
all_stopped "$TWO" "the second"
assert_equals "false" "$(jq --argjson p "$WORKER" '.agents[].processes[] | select(.pid == $p) | .paused' "$(latest)")" "it was not dot that stopped this one"
agent resume "$TWO"
assert_equals "0|T" "$RC|$("$REAL_PS" -o stat= -p "$WORKER" | cut -c1)" "so dot does not start it again"
assert_not_equals "T" "$("$REAL_PS" -o stat= -p "$TWO" | cut -c1)" "its agent goes on"
assert_equals "still" "$(counts "$WORK/one.own")" "the agent not named stays paused"
kill -CONT "$WORKER"

test_start "a_pid_another_process_has_now_gets_no_signal"
FILE="$(latest)"
jq '.agents[].processes[].born = "another time"' "$FILE" >"$WORK/changed" && cat "$WORK/changed" >"$FILE"
agent resume claude
assert_equals "0|still" "$RC|$(counts "$WORK/one.own")" "none of them is woken"
assert_contains "going on: 0, ended since: $(jq '[.agents[] | select(.agent == "claude").processes[] | select(.paused)] | length' "$FILE")" "$OUT" "it says none goes on, and how many are gone"
RC=0
(
  set --
  ui_err() { :; }
  source "$REPO_ROOT/plugins/agent/libexec/incident.sh"
  _inc_signal STOP "$TWO" "another time"
) || RC=$?
assert_equals "1|going" "$RC|$(goes_on "$WORK/two.below")" "nor is one stopped"
(source "$REPO_ROOT/plugins/agent/libexec/incident.sh" && for pid in $(jq -r '.agents[] | select(.agent == "claude").processes[].pid' "$FILE"); do _inc_signal CONT "$pid" "$(_inc_born "$pid")"; done)
assert_equals "going" "$(goes_on "$WORK/one.own")" "with its own start time it is"

test_start "processes_started_during_the_pause_are_caught"
cat >"$WORK/agents/agent" <<'EOF'
#!/bin/bash
for ((i = 0; i < 1500; i++)); do sleep 3 & echo "$i" >"$1.own"; echo x >"$1.below"; sleep 0.02; done
EOF
start goose "$WORK/three"
THREE=$STARTED
agent suspend goose
assert_equals "0" "$RC" "exit 0: $OUT"
assert_equals "still" "$(counts "$WORK/three.own")" "it starts no more"
assert_equals "0" "$(states "$THREE" | grep -c '[SR]' || true)" "none that it started runs"

test_start "without_a_place_for_the_evidence_nothing_is_paused"
mv "$S/dot/agent/incidents" "$WORK/incidents"
: >"$S/dot/agent/incidents"
agent suspend "$TWO"
rm "$S/dot/agent/incidents"
mv "$WORK/incidents" "$S/dot/agent/incidents"
assert_equals "1|going" "$RC|$(goes_on "$WORK/two.own")" "exit 1, and the agent goes on"
assert_contains "Cannot write the evidence" "$OUT" "it says why"

# The functions on their own, with stand-ins for what they call. No signal
# is sent here: kill is one that only writes down what it was asked.
inside() {
  (
    ui_err() { echo "error: $*"; }
    ui_ok() { :; }
    ui_info() { :; }
    kill() { echo "kill $*"; }
    source "$REPO_ROOT/plugins/agent/libexec/incident.sh"
    INC_KNOWN=" " INC_AGENTS="" INC_PROCS=""
    eval "$1" 2>&1
    echo "=$?"
  )
}

test_start "only_a_process_known_by_number_and_start_gets_a_signal"
assert_equals "kill -s STOP 77|=0" "$(inside '_inc_born() { echo then; }; _inc_signal STOP 77 then' | paste -sd'|' -)" "the one meant"
for words in "1 then" "0 then" "-1 then" "x7 then" "77 later"; do
  assert_equals "=1" "$(inside "_inc_born() { echo then; }; _inc_signal STOP $words")" "not $words"
done
assert_equals "=1" "$(inside '_inc_born() { :; }; _inc_signal STOP 77 ""')" "nor one with no start time"

test_start "an_agent_that_cannot_be_recorded_is_not_stopped"
assert_equals "=1" "$(inside '_inc_list() { :; }; _inc_new() { INC_FRESH="77	then"; }; _inc_record() { return 1; }; _inc_signal() { echo stopped; }; _inc_pause dir 77')" "it goes on"

test_start "an_agent_that_never_stops_starting_others_is_a_failure"
assert_equals "=1" "$(inside '_inc_list() { :; }; _inc_new() { INC_FRESH="77	then"; }; _inc_record() { :; }; _inc_signal() { :; }; _inc_pause dir 77' | tail -n 1)" "exit 1"
out="$(inside '_inc_folder() { echo "$WORK/some"; }; _inc_list() { :; }; _inc_boxed() { :; }; _inc_cwd() { :; }; _inc_pause() { return 1; }
  _agent_current_profile() { echo ask; }; dot_agent_session_log() { echo "logged $1 $3"; }
  INC_TARGETS=("77	claude	then"); _inc_suspend ""')"
assert_equals "logged suspend failed|=1" "$(paste -sd'|' - <<<"$out")" "and the log says so"

test_start "what_still_runs_is_told_from_what_ended"
# recorded: 1 runs on, 2 is stopped, 3 has ended, 4 dot did not stop, 5 is
# another process with that number now
assert_equals "101|=0" "$(inside '
  _inc_born() { [[ "$1" != 105 ]] && echo then || echo later; }
  for n in 101 102 103 105; do INC_PROCS+="9	$n	x	then	true"$'"'\\n'"'; done
  INC_PROCS+="9	104	x	then	false"$'"'\\n'"'
  _inc_running "$(printf "%s\t1\t%s\n" 101 S 102 T 104 S 105 S)"' | paste -sd'|' -)" "one of five"

test_start "whether_it_runs_in_the_sandbox"
LIST="$(printf '%s\t%s\tS\tthen\t%s\n' 10 1 bwrap 11 10 claude 12 1 codex)"
export LIST
assert_equals "true|=0" "$(inside 'uname() { echo Linux; }; _inc_boxed "$LIST" 11' | paste -sd'|' -)" "below bubblewrap it does"
assert_equals "false|=0" "$(inside 'uname() { echo Linux; }; _inc_boxed "$LIST" 12' | paste -sd'|' -)" "elsewhere not"
assert_equals "null|=0" "$(inside 'uname() { echo Darwin; }; _inc_boxed "$LIST" 11' | paste -sd'|' -)" "macOS does not say"

test_start "the_evidence_is_replaced_whole_or_not_at_all"
echo old >"$WORK/kept"
assert_equals "=1|old" "$(inside ': | _inc_save "$WORK/kept"')|$(cat "$WORK/kept")" "nothing to write changes nothing"

test_start "an_agent_cannot_pause_itself"
# The command runs below this one, which would stop before it could write.
cat >"$WORK/agents/agent" <<'EOF'
#!/bin/bash
echo x | tee "$1.own" >"$1.below"
while [[ ! -e "$1.go" ]]; do sleep 0.05; done
HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" \
  NO_COLOR=1 PATH="$WORK/stubs:$PATH" bash "$DOT" agent suspend --all --dry-run >"$1.out" 2>&1 </dev/null
echo done >"$1.done"
sleep 60
EOF
export DOT="$REPO_ROOT/bin/dot"
start crush "$WORK/four"
FOUR=$STARTED
: >"$WORK/four.go"
for _ in $(seq 200); do
  [[ ! -e "$WORK/four.done" ]] || break
  sleep 0.05
done
assert_contains "claude $ONE" "$(cat "$WORK/four.out")" "it can pause another"
assert_not_contains "crush $FOUR" "$(cat "$WORK/four.out")" "and not the one it runs in"

test_start "a_script_with_an_agents_name_is_that_agent"
# As npm's agents run: node /…/bin/qwen. Only here the real name is used.
cp "$WORK/agents/worker" "$WORK/agents/qwen.js"
cat >"$WORK/agents/list" <<EOF
source "$REPO_ROOT/lib/dot/ai-roster.sh"
source "$REPO_ROOT/plugins/agent/libexec/incident.sh"
_inc_list
EOF
(exec bash "$WORK/agents/qwen.js" "$WORK/five" >/dev/null 2>&1) &
FIVE=$!
disown "$FIVE"
echo "$FIVE" >>"$WORK/roots"
echo "$FIVE node" >>"$WORK/names"
sleep 0.2
assert_equals "qwen" "$(PATH="$WORK/stubs:$PATH" bash "$WORK/agents/list" | awk -F'\t' -v p="$FIVE" '$1 == p { print $6 }')" "node running qwen.js"
assert_equals "-" "$(PATH="$WORK/stubs:$PATH" bash "$WORK/agents/list" | awk -F'\t' -v p="$OTHER" '$1 == p { print $6 }')" "the editor is none"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
