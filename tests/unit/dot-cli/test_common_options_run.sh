#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# --quiet, --plain, --no-color and --no-motion, run for real on a terminal.
# test_dot_options.sh asks the router what it would run; here the commands
# run, and what they show and which programs they start is what counts. Every
# program that draws a screen is a stand-in that says it was started.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d -t dot-common-options.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home" "$WORK/run"

# Each stand-in writes its name, its arguments and mise's own switch.
for name in dot-ai-tui dot-ui fzf gum mise hyperfine; do
  printf '%s\n' '#!/bin/sh' 'echo "${0##*/} $* [${CLX_NO_PROGRESS:-}]" >>"$CALLS"' \
    'case "${0##*/} $1" in "gum style") shift $(($# - 1)); echo "$1" ;; esac' >"$WORK/bin/$name"
done
printf '%s\n' '#!/bin/sh' 'exit 0' >"$WORK/bin/zsh"
chmod +x "${WORK:?}/bin/"*

# on_tty COMMAND...: run it with a terminal for its output. Sets OUT to what
# it shows, RC to its status and CALLS to the programs it started.
on_tty() {
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i "${TRACE_ENV[@]}" HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/run" TMPDIR="$WORK" CALLS="$WORK/calls" \
    LANG=en_US.UTF-8 TERM=xterm-256color DOTFILES_NONINTERACTIVE=1 PATH="$WORK/bin:$PATH" \
    python3 -c 'import os, pty, sys; sys.exit(os.WEXITSTATUS(pty.spawn(sys.argv[1:])))' \
    "$@" </dev/null)" || RC=$?
  OUT="${OUT//$'\r'/}"
  CALLS="$(<"$WORK/calls")"
}
dot_on_tty() { on_tty "$BASH" "$REPO_ROOT/bin/dot" "$@"; }

# started NAME: the program NAME was started.
started() { [[ $'\n'"$CALLS" == *$'\n'"$1 "* ]]; }

test_start "plain_opens_no_ai_screen"
dot_on_tty ai
assert_true "started dot-ai-tui" "without the option, the screen opens"
dot_on_tty ai --plain
assert_false "started dot-ai-tui" "with it, the screen stays closed"
assert_equals "0" "$RC" "and dot ai lists the agents instead"
assert_contains "Claude" "$OUT" "by name"

test_start "plain_opens_no_list_to_pick_from"
pick='printf "alpha\nbeta\n" | "$0" "$1/bin/dot" ui select --header Which'
on_tty "$BASH" -c "$pick" "$BASH" "$REPO_ROOT"
assert_true "started dot-ui" "without the option, a list opens"
on_tty "$BASH" -c "$pick --plain" "$BASH" "$REPO_ROOT"
assert_equals "" "$CALLS" "with it, dot-ui, fzf and gum all stay closed"
assert_contains $'Which\nalpha\nbeta' "$OUT" "and the choices are printed"

test_start "plain_tool_set_asks_for_the_tool"
dot_on_tty tool set
assert_true "started mise" "without the option, mise opens its own list"
dot_on_tty tool set --plain
assert_equals "64" "$RC" "with it, the tool has to be named"
assert_false "started mise" "and mise is not started"
assert_contains "usage: dot tool set TOOL@VERSION" "$OUT" "the message says how"
dot_on_tty tool set --plain node@22
assert_contains "mise use node@22 " "$CALLS" "a named tool is set as ever"

test_start "quiet_hides_the_banner_of_a_command_with_its_own_quiet"
dot_on_tty security score show
assert_contains "DOTFILES" "$OUT" "without the option, there is a banner"
dot_on_tty security score show --quiet
assert_not_contains "DOTFILES" "$OUT" "with it, there is none"
assert_contains "/100" "$OUT" "but it does show the score"

test_start "no_motion_reaches_the_programs_that_draw"
dot_on_tty doctor perf measure --no-motion
assert_contains "--style basic" "$CALLS" "hyperfine draws no moving bar"
dot_on_tty doctor perf measure
assert_true "started hyperfine" "without the option, it is started too"
assert_not_contains "--style" "$CALLS" "and chooses for itself"
dot_on_tty tool remove --no-motion
assert_contains "mise prune --dry-run [1]" "$CALLS" "mise draws no moving line"
dot_on_tty tool remove
assert_contains "mise prune --dry-run []" "$CALLS" "and does without the option"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
