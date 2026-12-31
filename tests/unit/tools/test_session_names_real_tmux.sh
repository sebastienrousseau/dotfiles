#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Session names (docs/SESSIONS.md) on a real tmux server of this test's own:
# the picker ends only the session that was chosen, and tmks leaves agents.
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
WORK="$(mktemp -d /tmp/dot-names.XXXXXX)"
unset TMUX TMUX_PANE
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
# The tmux that the scripts find has its socket by path: one that is given a
# folder falls back to the server of the person who runs the test when that
# folder is missing. No server is ended, only the sessions of this socket.
printf '#!/bin/sh\nexec "%s" -S "%s" "$@"\n' "$(command -v tmux)" "$WORK/socket" >"$STUBS/tmux"
chmod +x "${STUBS:?}/tmux"
export HOME="$WORK" PATH="$STUBS:$PATH"
clean() {
  local id
  for id in $("$STUBS/tmux" list-sessions -F '#{session_id}' 2>/dev/null); do "$STUBS/tmux" kill-session -t "$id"; done
  rm -rf "${WORK:?}"
}
trap clean EXIT
start() { tmux -f /dev/null new-session -d -s "$1" "sleep 60"; }
names() { tmux list-sessions -F '#{session_name}' | sort | paste -sd ' ' -; }

# The picker's fzf: it answers with a session that ends before it is acted on.
cat >"$STUBS/fzf" <<'FZF'
#!/usr/bin/env bash
cat >/dev/null
tmux kill-session -t "=$PICK:"
echo "$PICK"
FZF
chmod +x "${STUBS:?}/fzf"

test_start "ending_a_session_that_is_gone_ends_no_other"
start CLA-harbor
start CLA-harbor-review
PICK=CLA-harbor \
  bash "$REPO_ROOT/defaults/dot_local/bin/executable_tmux-sessionizer" --kill >/dev/null 2>&1
assert_equals "CLA-harbor-review" "$(names)" "the one whose name begins the same is still there"

test_start "tmks_ends_your_other_sessions_and_no_agent"
start mine
start other
start notes
start old-agent
tmux set-option -t "=old-agent:" @dot_agent 1
start named-by-hand
tmux set-option -t "=named-by-hand:" @dot_agent_bin codex
# Without a client tmux takes the pane this runs in for the current one.
TMUX_PANE="$(tmux list-panes -t "=mine:" -F '#{pane_id}')"
export TMUX_PANE
source "$REPO_ROOT/defaults/.chezmoitemplates/aliases/tmux/tmux.aliases.sh"
tmks
assert_equals "CLA-harbor-review mine named-by-hand old-agent" "$(names)" "yours are ended, the current one and the agents stay"

test_start "the_facts_of_a_session_can_be_asked_for"
tmux set-option -t "=CLA-harbor-review:" @dot_role review
assert_equals "CLA-harbor-review" \
  "$(tmux list-sessions -f '#{==:#{@dot_role},review}' -F '#{session_name}')" "by its role"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
