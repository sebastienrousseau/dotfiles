#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tmux on Beonux: one quiet bar, in the terminal's own colours.
#
# The settings are loaded by a tmux of the test's own, which a second one shows,
# so that the bar is drawn and can be read.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v tmux >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: tmux or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

# Short: the name of a socket has room for a hundred letters.
W="$(mktemp -d /tmp/dot-tb.XXXXXX)"
mkdir -p "$W/home"
own() { env -u TMUX -u TMUX_PANE HOME="$W/home" TMUX_TMPDIR="$W" TERM=xterm-256color SHELL=/bin/sh LANG=C.UTF-8 tmux "$@"; }
inner() { own -L inner "$@"; }
outer() { own -L outer "$@"; }
# Only the two servers of this folder.
trap 'inner kill-server 2>/dev/null; outer kill-server 2>/dev/null; rm -rf "${W:?}"' EXIT

# render <profile>: tmux.conf with that profile.
render() {
  printf '[data]\nprofile = "%s"\n' "$1" >"$W/chezmoi.toml"
  env -i HOME="$W/home" PATH="$PATH" chezmoi --config "$W/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$W/state.boltdb" \
    execute-template <"$REPO_ROOT/defaults/dot_config/tmux/tmux.conf.tmpl"
}

# soon <expected> <command...>: what the command says, as soon as it is that.
soon() {
  local want="$1" said="" i
  shift
  for ((i = 0; i < 50; i++)); do
    said="$("$@" 2>/dev/null)"
    [[ "$said" == *"$want"* ]] && break
    sleep 0.1
  done
  printf '%s' "$said"
}
bar() { outer capture-pane -p -t shown | tail -n 1; }
coloured_bar() { outer capture-pane -pe -t shown | tail -n 1; }

render beonux >"$W/tmux.conf"

test_start "it_starts_no_program_that_beonux_does_not_have"
assert_equals "" "$(grep -nE '\.local/bin|#\(|@plugin|tpm|"cb"|dot theme' <(grep -v '^ *#' "$W/tmux.conf"))" "no script, no plugin, nothing in the bar"

test_start "its_colours_are_those_of_the_terminal"
assert_equals "" "$(grep -niE '(fg|bg|colour |style.*)[= ]"?#[0-9a-f]{6}' "$W/tmux.conf")" "light and dark follow the desktop by themselves"

test_start "it_loads_without_an_error"
said="$(inner -f "$W/tmux.conf" new-session -d -s work -n edit -x 100 -y 20 cat 2>&1)"
assert_equals "" "$said" "tmux says nothing"
errors="$(inner source-file "$W/tmux.conf" 2>&1)"
assert_equals "" "$errors" "and nothing when it is loaded again"

outer -f /dev/null new-session -d -s shown -x 100 -y 20 \
  "env -u TMUX TMUX_TMPDIR='$W' tmux -L inner attach -t work" >/dev/null 2>&1
outer set -g status off

test_start "one_window_needs_no_bar"
assert_equals "off" "$(soon off inner show -v -t work status)" "the whole window is for the work"

test_start "a_second_window_brings_the_bar"
inner new-window -d -n logs cat
assert_contains "1 edit" "$(soon "2 logs" bar)" "the window in use"
assert_contains "work" "$(bar)" "and the session"

test_start "the_window_in_use_is_told_without_colour"
assert_contains $'\e[1m' "$(coloured_bar)" "it is bold"

test_start "a_bell_and_new_output_have_a_sign"
inner send-keys -t work:logs $'\a' Enter
assert_contains "logs !" "$(soon "logs !" bar)" "a bell is a !"
inner new-window -d -n more cat
inner send-keys -t work:more hello Enter
assert_contains "more +" "$(soon "more +" bar)" "new output is a +"

test_start "states_are_words"
outer send-keys -t shown C-a
assert_contains "prefix" "$(soon prefix bar)" "the prefix waits for a key"
outer send-keys -t shown '['
assert_contains "copy" "$(soon copy bar)" "what is shown stands still"
outer send-keys -t shown Escape

test_start "a_long_name_leaves_room"
inner rename-window -t work:1 "$(printf 'n%.0s' {1..60})"
assert_contains "2 logs" "$(soon "nnn" bar)" "the others are still there"

test_start "the_bar_goes_with_the_last_choice"
inner kill-window -t work:logs
inner kill-window -t work:more
assert_equals "off" "$(soon off inner show -v -t work status)" "one window again"

test_start "the_keys_reach_the_program"
assert_equals "on" "$(inner show -gv extended-keys)" "Shift+Enter is not Enter"
assert_contains "sync" "$(inner show -sv terminal-features)" "a picture comes in one piece"
assert_contains "dot ai" "$(inner list-keys -T prefix A)" "the agents are two keys away"

test_start "every_other_profile_keeps_its_theme"
render laptop >"$W/laptop.conf"
assert_contains "@dot_session_colour" "$(<"$W/laptop.conf")" "a colour for each session"
assert_contains "tmux-status system" "$(<"$W/laptop.conf")" "and the bar on top"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
