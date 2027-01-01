#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What an agent does stands on its tmux session (@dot_state): its hook writes
# it, the picker shows it, and only sessions that are over are cleaned up. A
# real tmux, on a socket of this test.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v tmux >/dev/null 2>&1; then
  echo "SKIP: tmux is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

# Under /tmp: tmux's socket path must fit sun_path.
WORK="$(mktemp -d /tmp/dot-state.XXXXXX)"
unset TMUX TMUX_PANE XDG_STATE_HOME XDG_RUNTIME_DIR
STUBS="$WORK/stubs" SOCKET="$WORK/socket"
mkdir -p "$STUBS"
printf '#!/bin/sh\nexec "%s" -S "%s" "$@"\n' "$(command -v tmux)" "$SOCKET" >"$STUBS/tmux"
printf '#!/bin/sh\ncat >/dev/null\n' >"$STUBS/fzf"
chmod +x "${STUBS:?}/tmux" "${STUBS:?}/fzf"
export HOME="$WORK" PATH="$STUBS:$PATH" NO_COLOR=1 DOTFILES_DIR="$WORK/none"
clean() {
  local id
  for id in $(tmux list-sessions -F '#{session_id}' 2>/dev/null); do tmux kill-session -t "$id"; done
  rm -rf "${WORK:?}"
}
trap clean EXIT

picker() { bash "$REPO_ROOT/defaults/dot_local/bin/executable_tmux-sessionizer" "$@" 2>&1; }
# agent NAME PROGRAM: a session that the launcher marked, running PROGRAM.
agent() {
  tmux -f /dev/null new-session -d -s "$1" "$2"
  tmux set-option -t "=$1:" @dot_agent_bin claude
}
# event NAME EVENT: the hook of the agent in that session.
event() {
  local pane
  pane="$(tmux list-panes -t "=$1:" -F '#{pane_id}')"
  printf '{"hook_event_name":"%s","session_id":"s-%s","cwd":"/x"}' "$2" "$1" |
    TMUX="$SOCKET,1,0" TMUX_PANE="$pane" bash "$REPO_ROOT/plugins/cli/libexec/hook.sh" --agent claude
}
state() { tmux show-options -qv -t "=$1:" @dot_state; }

agent CLA-harbor "sleep 60"
agent CLA-harbor-review "sh"
agent CLA-harbor-test "sleep 60"
agent MASTER-harbor "sh"

test_start "the_hook_writes_the_state_on_its_own_session"
event CLA-harbor UserPromptSubmit
assert_equals "running" "$(state CLA-harbor)" "while it works"
event CLA-harbor Stop
assert_equals "idle" "$(state CLA-harbor)" "when it is done"
assert_equals "" "$(state CLA-harbor-review)" "and on no other"

test_start "outside_tmux_the_hook_asks_no_tmux"
printf '{"hook_event_name":"Stop","session_id":"s-out","cwd":"/x"}' | bash "$REPO_ROOT/plugins/cli/libexec/hook.sh" --agent claude
assert_equals 0 "$?" "and goes well"
mkdir "$WORK/asked"
printf '#!/bin/sh\necho "$*" >>"%s/asked/log"\n' "$WORK" >"$WORK/asked/tmux"
chmod +x "${WORK:?}/asked/tmux"
: >"$WORK/asked/log"
for where in "|%1" "$SOCKET,1,0|" "$SOCKET,1,0|x%1" "$SOCKET,1,0|%1x"; do
  printf '{"hook_event_name":"Stop","session_id":"s-out","cwd":"/x"}' |
    PATH="$WORK/asked:$PATH" TMUX="${where%|*}" TMUX_PANE="${where#*|}" bash "$REPO_ROOT/plugins/cli/libexec/hook.sh" --agent claude
done
assert_equals "" "$(grep dot_state "$WORK/asked/log")" "nor with no server, no pane, or a name that is no pane"

test_start "the_picker_shows_the_state"
event CLA-harbor UserPromptSubmit
assert_contains "running" "$(picker --list | grep 'CLA-harbor	')" "beside the name"
line="$(picker --list | grep 'CLA-harbor	')"
event CLA-harbor-review Stop
assert_equals 1 "$(picker --list | grep -E 'running|idle' | sed 's/running.*//; s/idle.*//' | awk '{ print length }' | sort -u | wc -l | tr -d ' ')" \
  "each state in the same column"
tmux send-keys -t "=CLA-harbor-review:" "echo seen-on-its-screen" Enter
sleep 0.5
assert_contains "seen-on-its-screen" "$(FZF_PREVIEW_LINES=5 picker --preview "$(picker --list | grep 'CLA-harbor-review	')")" \
  "and the end of what is on the screen, in few lines too"
assert_equals "" "$(picker --preview "$line" | tr -d '[:space:]')" "an empty one is empty"

test_start "only_what_is_over_is_cleaned_up"
for name in CLA-harbor-review CLA-harbor-test MASTER-harbor; do event "$name" SessionEnd; done
assert_equals "Over: CLA-harbor-review" "$(picker --clean | head -n 1)" "it is named first"
assert_equals 4 "$(tmux list-sessions | wc -l | tr -d ' ')" "and nothing ended"
picker --clean --yes >/dev/null
assert_equals "CLA-harbor CLA-harbor-test MASTER-harbor" "$(tmux list-sessions -F '#{session_name}' | sort | paste -sd ' ' -)" \
  "a working agent, a session with a program in it and yours stay"
assert_contains "No agent's session is over" "$(picker --clean)" "a second time there is nothing"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
