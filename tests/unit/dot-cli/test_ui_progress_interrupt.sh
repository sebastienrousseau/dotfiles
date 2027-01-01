#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Ctrl-C while a line moves (ui_spinner_start, ui_run_cmd): the cursor comes
# back, the work stops, the caller's own handler still runs, and the script
# ends as an interrupted one. On a pseudo-terminal, as a person would do it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
unset NO_COLOR DOTFILES_ACCESSIBILITY
SHOW=$'\033[?25h' HIDE=$'\033[?25l'

# press KEYS BODY: run BODY after ui.sh on a terminal and type KEYS once
# "Backing up" shows; sets OUT and RC.
press() {
  printf 'set -euo pipefail\nsource "%s/lib/dot/ui.sh"\n%s\necho CARRIED ON\n' "$REPO_ROOT" "$2" >"${WORK:?}/s.sh"
  RC=0
  OUT="$(TERM=xterm-256color python3 "$REPO_ROOT/tests/framework/pty_run.py" --timeout 20 \
    --after "Backing up" --send "$1" -- "${BASH:-bash}" "$WORK/s.sh")" || RC=$?
}

# cursor_ends_shown WHAT: the cursor was hidden, then shown for good.
cursor_ends_shown() {
  local after_last_hide="${OUT##*"$HIDE"}"
  assert_contains "$HIDE" "$OUT" "$1: the cursor was hidden"
  assert_contains "$SHOW" "$after_last_hide" "$1: and is shown at the end"
}

# The work leaves its process number, then a file if it was left to finish.
WORKER="bash -c 'echo \$\$ >\"$WORK/pid\"; sleep 3; touch \"$WORK/finished\"'"

test_start "interrupted_spinner"
press '\x03' 'ui_spinner_start "Backing up"; sleep 3; ui_spinner_stop'
assert_equals 130 "$RC" "ends as an interrupted script"
assert_not_contains "CARRIED ON" "$OUT" "nothing after it runs"
cursor_ends_shown "spinner"

test_start "interrupted_run_cmd"
press '\x03' "ui_run_cmd 'Backing up' 0 1 $WORKER"
assert_equals 130 "$RC" "ends as an interrupted script"
cursor_ends_shown "run_cmd"
sleep 0.3
assert_false "kill -0 '$(cat "$WORK/pid")' 2>/dev/null" "the work has stopped too"

test_start "doctor_ends_when_the_tool_it_asks_takes_the_key"
mkdir -p "${WORK:?}/bin" "${WORK:?}/home"
# In Python: a shell with a trap still dies of the signal now and then. The
# question is the one about a tool that is not on PATH, so PATH is short.
PY="$(python3 -c 'import sys; print(sys.executable)')"
cat >"${WORK:?}/bin/mise" <<EOF
#!$PY
import signal, sys, time
if "--installed" in sys.argv:
    signal.signal(signal.SIGINT, lambda *_: sys.exit(1))
    with open("/dev/tty", "w") as tty:
        tty.write("MISE ASKED\n")
    time.sleep(3)
sys.exit(1)
EOF
chmod +x "${WORK:?}/bin/mise"
RC=0
OUT="$(env -i HOME="$WORK/home" XDG_RUNTIME_DIR="$WORK/home" TMPDIR="$WORK/home" TERM=xterm LANG=C \
  PATH="$WORK/bin:/usr/bin:/bin" "$PY" "$REPO_ROOT/tests/framework/pty_run.py" --timeout 60 \
  --after "MISE ASKED" --send '\x03' -- "${BASH:-bash}" "$REPO_ROOT/plugins/doctor/libexec/diagnose.sh")" || RC=$?
assert_contains "MISE ASKED" "$OUT" "mise was asked"
assert_equals 130 "$RC" "mise ends as if it had failed; dot doctor stops all the same"
assert_not_contains "Performance" "$OUT" "and no later check runs"

test_start "the_callers_handler_still_runs"
press '\x03' 'trap "echo CLEANED; exit 7" INT; ui_spinner_start "Backing up"; sleep 3; ui_spinner_stop'
assert_equals 7 "$RC" "with the caller's own status"
assert_contains "CLEANED" "$OUT" "and its own work"
press '' 'trap "echo CLEANED" INT; ui_spinner_start "Backing up"; sleep 0.3; ui_spinner_stop; trap -p INT'
assert_contains "trap -- 'echo CLEANED' SIGINT" "$OUT" "it is given back when the spinner stops"

test_start "the_line_says_what_the_caller_said"
press '' 'ui_run_cmd "Backing up" 0 0 sleep 0.3'
assert_not_contains "Installing" "$OUT" "nothing is installed"
assert_not_contains "1/0" "$OUT" "no counter without a total"
press '' 'ui_run_cmd "Backing up" 2 5 sleep 0.3'
assert_contains "3/5" "$OUT" "a counter with one"
press '' 'ui_run_cmd "Backing up" 0 0 bash -c "exit 9" || echo "rc=$?"'
assert_contains "rc=9" "$OUT" "the status is the command's"

test_start "nothing_moves_when_the_user_said_so"
press '' 'DOTFILES_NO_MOTION=1; ui_run_cmd "Backing up" 0 0 sleep 0.3; ui_spinner_start "Waiting"; ui_spinner_stop'
assert_not_contains "$HIDE" "$OUT" "--no-motion: the cursor is left alone"
assert_contains "Backing up" "$OUT" "but the result is told"
assert_contains "Waiting..." "$OUT" "and what is waited for"
press '' 'DOTFILES_NO_MOTION=1; ui_run_cmd "Backing up" 0 0 bash -c "exit 9" || echo "it failed"'
assert_contains "it failed" "$OUT" "a command that failed is a failure"
press '' 'DOT_QUIET=1; ui_spinner_start "Waiting"; ui_spinner_stop'
assert_not_contains "Waiting" "$OUT" "--quiet: not that"
assert_contains "CARRIED ON" "$OUT" "and the work goes on after it"

test_start "a_terminal_whose_width_is_no_number_has_none"
press '' 'source "$_UI_LIB_DIR/ui-table.sh"; stty() { echo "24 x80"; }; _ui_table_width && echo "wide $REPLY" || echo none
stty() { echo "24 80"; }; _ui_table_width && echo "wide $REPLY"'
assert_contains "none" "$OUT" "so a table is kept whole"
assert_contains "wide 80" "$OUT" "and a number is taken"

print_summary
