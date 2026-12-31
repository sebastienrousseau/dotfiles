#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The bar of a real tmux, seen in windows of several widths: the session's
# name is whole, the folder is whole or not there, and a home folder without
# tmux-status opens no error in the pane.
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
WORK="$(mktemp -d /tmp/dot-widths.XXXXXX)"
unset TMUX TMUX_PANE SSH_CONNECTION
CONFIG="$REPO_ROOT/tests/fixtures/theme-render/linux/berlin-dark/tmux.golden"
NAME=CLA-beonu-core-release-2 FOLDER=beonux-terminal
export HOME="$WORK/home" LC_ALL="${LC_ALL:-C.UTF-8}"
mkdir -p "$HOME/.local/bin" "$WORK/$FOLDER"
printf '#!/bin/sh\n[ "$1" != agents ] || echo "4 agents"\n' >"$HOME/.local/bin/tmux-status"
chmod +x "${HOME:?}/.local/bin/tmux-status"
outer() { tmux -S "$WORK/outer" "$@"; }
end_all() {
  local socket id
  for socket in "$WORK"/outer "$WORK"/in*; do
    for id in $(tmux -S "$socket" list-sessions -F '#{session_id}' 2>/dev/null); do
      tmux -S "$socket" kill-session -t "$id" 2>/dev/null
    done
  done
  rm -rf "${WORK:?}"
}
trap end_all EXIT

# start SOCKET [SSH]: a session with the longest name, over SSH when SSH is set.
start() {
  SSH_CONNECTION="${2:-}" tmux -S "$WORK/$1" -f "$CONFIG" new-session -d -s "$NAME" -x 100 -y 5 -c "$WORK/$FOLDER" "sleep 60"
}
# seen SOCKET WIDTH: its screen in a window of that width.
seen() {
  local try out="" at="w$1-$2"
  outer -f /dev/null new-session -d -s "$at" -x "$2" -y 6 "env -u TMUX TERM=xterm-256color tmux -u -S $WORK/$1 attach"
  for ((try = 0; try < 50; try++)); do
    out="$(outer capture-pane -p -t "=$at:")"
    [[ "$out" != *[0-9][0-9]:[0-9][0-9]* ]] || break
    sleep 0.1
  done
  outer kill-session -t "=$at:" 2>/dev/null
  printf '%s\n' "$out"
}

start in1
start in2 "192.0.2.1 5 192.0.2.2 22"
for socket in in1 in2; do
  test_start "bar_${socket}_whole_or_absent"
  for width in 120 90 79 60 45 40 36; do
    screen="$(seen "$socket" "$width")"
    assert_contains "$NAME" "$screen" "$width columns: the name is whole"
    rest="${screen//$FOLDER/}"
    assert_equals "" "$(grep -oE '[a-z-]*nal( |$)' <<<"$rest" | head -n 1)" "$width columns: no piece of the folder"
  done
  assert_contains "$FOLDER" "$(seen "$socket" 120)" "with room the folder is there"
done

test_start "no_error_without_tmux_status"
rm "${HOME:?}/.local/bin/tmux-status"
tmux -S "$WORK/in1" -f "$CONFIG" new-session -d -s second "sleep 60"
tmux -S "$WORK/in1" rename-session -t "=second:" third
sleep 0.5
assert_equals "0" "$(tmux -S "$WORK/in1" list-panes -a -F '#{pane_in_mode}' | sort -u)" "no pane shows a message in place of its program"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
