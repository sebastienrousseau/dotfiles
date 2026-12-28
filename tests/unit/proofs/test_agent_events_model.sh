#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# proofs/Dotfiles/Events.lean says what state an agent is in after the events
# its hooks report. Here `dot cli hook run` gets them and writes the state.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-events.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
unset TMUX_PANE HC_TERMINAL_ID DOT_HOOK_OSC7501 XDG_RUNTIME_DIR
KEPT="$XDG_STATE_HOME/dot/cli/agents/claude/one.json"

events_row() {
  local event state=-
  rm -f "${KEPT:?}"
  for event in $1; do
    printf '{"hook_event_name":"%s","notification_type":"%s","session_id":"one","cwd":"/w"}' \
      "${event%%:*}" "${event#*:}" | bash "$REPO_ROOT/plugins/cli/libexec/hook.sh"
  done
  [[ ! -f "$KEPT" ]] || state="$(sed -n 's/.*"state":"\([a-z]*\)".*/\1/p' "$KEPT")"
  printf '%s\t%s\n' "$1" "$state"
}
test_start "a_session_is_in_the_state_the_model_says"
proof_replay agent-events events_row

print_summary
