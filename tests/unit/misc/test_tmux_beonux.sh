#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tmux on Beonux: one quiet line, in the terminal's own colours.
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

test_start "the_bar_is_one_quiet_line"
inner new-window -d -n logs cat
soon "• logs" bar >/dev/null
assert_equals "yes" "$([[ "$(bar)" == $' \xef\x92\x89'"  work  "* ]] && echo yes)" "a terminal and the session at the left"
line="$(bar)"
before="${line%%• edit*}"
# A shell without UTF-8 counts the bytes of the sign.
gap="${before/$'\xef\x92\x89'/.}"
# 100 columns, 14 of them for the windows.
assert_equals "43" "${#gap}" "the windows in the middle of the whole line"
assert_equals "yes" "$([[ "$line" =~ " "[0-2][0-9]:[0-5][0-9]" "*$ ]] && echo yes || echo "$line")" "the time at the right"
assert_not_contains $'\e[4' "$(coloured_bar | sed $'s/\e\\[49m//g')" "nothing in it is filled"

test_start "the_window_in_use_is_told_without_colour"
assert_contains $'\e[1m' "$(coloured_bar)" "it is bold"

test_start "a_bell_has_a_sign"
inner send-keys -t work:logs $'\a' Enter
assert_contains "! logs" "$(soon "! logs" bar)" "in the place of the dot"

test_start "states_are_words"
outer send-keys -t shown C-a
assert_contains "prefix" "$(soon prefix bar)" "the prefix waits for a key"
assert_equals "yes" "$([[ "$(bar)" == "$before• edit  "* ]] && echo yes)" "the windows stay where they are"
outer send-keys -t shown '['
assert_contains "copy" "$(soon copy bar)" "what is shown stands still"
outer send-keys -t shown q
inner split-window -t work:1 cat
inner resize-pane -Z -t work:1
assert_contains "edit full" "$(soon full bar)" "one pane has all the room"
inner setw -t work:1 synchronize-panes on
assert_contains "typing in all panes" "$(soon typing bar)" "every pane gets the keys"
inner setw -t work:1 synchronize-panes off

test_start "a_long_name_leaves_room"
inner rename-window -t work:1 "$(printf 'n%.0s' {1..60})"
assert_contains "logs" "$(soon "nnn" bar)" "the others are still there"

test_start "a_narrow_window_keeps_the_window_in_use_and_the_time"
inner rename-window -t work:1 edit
outer resize-window -t shown -x 40 -y 20
assert_contains "edit" "$(soon "edit" bar)" "the window in use"
assert_equals "yes" "$([[ "$(bar)" =~ " work  ".*" "[0-2][0-9]:[0-5][0-9]" "*$ ]] && echo yes || echo "$(bar)")" "nothing is written over"
inner rename-session -t work "$(printf 's%.0s' {1..60})"
assert_contains "ssss  " "$(soon "sss" bar)" "a long name of the session is cut, with room after it"
assert_equals "yes" "$([[ "$(bar)" =~ " "[0-2][0-9]:[0-5][0-9]" "*$ ]] && echo yes || echo "$(bar)")" "and the time"
inner rename-session -t "$(inner list-sessions -F '#{session_name}')" work
outer resize-window -t shown -x 100 -y 20
inner rename-window -t work:1 "$(printf 'n%.0s' {1..60})"

test_start "more_windows_than_fit_show_the_one_in_use"
for n in 11 12 13 14 15 16 17 18 19 20 21 22; do inner new-window -d -t "work:$n" -n "window-$n" cat; done
inner select-window -t work:22
assert_contains "window-22" "$(soon window-22 bar)" "at the end"
inner select-window -t work:1
assert_contains "nnn" "$(soon nnn bar)" "and at the start"
assert_equals "yes" "$([[ "$(bar)" =~ " work  ".*" "[0-2][0-9]:[0-5][0-9]" "*$ ]] && echo yes || echo "$(bar)")" "the session and the time are always there"

test_start "the_keys_reach_the_program"
assert_equals "on" "$(inner show -gv extended-keys)" "Shift+Enter is not Enter"
assert_contains "sync" "$(inner show -sv terminal-features)" "a picture comes in one piece"
assert_contains "dot ai" "$(inner list-keys -T prefix A)" "the agents are two keys away"

test_start "ctrl_l_still_clears_the_screen"
assert_equals "" "$(inner list-keys -T root | grep -E '^bind-key +-T root +C-[hjkl] ')" "h, j, k and l move between panes after the prefix only"
assert_contains "select-pane -L" "$(inner list-keys -T prefix h)" "and there they do"

test_start "a_window_has_the_name_of_its_program"
inner new-window -d -t work:9
soon '$' inner capture-pane -p -t work:9 >/dev/null # a shell that still starts can lose what is typed
inner send-keys -t work:9 'sleep 60' Enter
assert_contains "sleep" "$(soon sleep inner list-windows -t work -F '#{window_name}')" "not the one of the shell"
assert_contains "nnn" "$(inner list-windows -t work -F '#{window_name}')" "a name that a person gave stays"

test_start "every_other_profile_keeps_its_theme"
render laptop >"$W/laptop.conf"
assert_contains "@dot_session_colour" "$(<"$W/laptop.conf")" "a colour for each session"
assert_contains "tmux-status system" "$(<"$W/laptop.conf")" "and the bar on top"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
