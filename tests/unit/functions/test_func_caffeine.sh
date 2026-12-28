#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# caffeine on each system: the daemon's loop, starting and stopping, status
# and diagnostics. uname and the tools that keep a screen awake are stubs,
# and a stub `sleep` steps the daemon through its states and ends it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FUNC_FILE="$REPO_ROOT/defaults/.chezmoitemplates/functions/misc/caffeine.sh"
WORK="$(mktemp -d -t dot-caffeine.XXXXXX)"
STUBS="$WORK/stubs"
CONFIG="$WORK/config/caffeine"
LOCK="$CONFIG/caffeine.lock"
STATE="$CONFIG/caffeine.state"
REAL_SLEEP="$(type -P sleep)"
mkdir -p "$STUBS" "$CONFIG"
# Stand-ins for a daemon or caffeinate: ended here if a test did not.
STARTED=()
cleanup() {
  local pid
  for pid in ${STARTED[@]+"${STARTED[@]}"} $(cat "$WORK/caffeinate.pids" 2>/dev/null); do
    kill "$pid" 2>/dev/null
  done
  rm -rf "$WORK"
}
trap cleanup EXIT

printf '#!/bin/sh\necho "$SYSTEM"\n' >"$STUBS/uname"
for tool in xdg-screensaver xset powershell.exe; do
  printf '#!/bin/sh\necho "${0##*/} $*" >>"%s"\n' "$WORK/calls" >"$STUBS/$tool"
done
printf '#!/bin/sh\necho "caffeinate $*" >>"%s"\necho $$ >>"%s"\nexec "%s" 60 >/dev/null 2>&1\n' \
  "$WORK/calls" "$WORK/caffeinate.pids" "$REAL_SLEEP" >"$STUBS/caffeinate"
# The daemon's first pause turns the state to active, the next ends it.
cat >"$STUBS/sleep" <<EOF
#!/bin/sh
echo "sleep \$1" >>"$WORK/calls"
if [ "\$(cat "$STATE" 2>/dev/null)" = inactive ]; then echo active >"$STATE"; else rm -f "$STATE"; fi
EOF
chmod +x "${STUBS:?}"/*

# run_caffeine SYSTEM ARGS...: run the file as a script; sets OUT and RC.
run_caffeine() {
  local system="$1"
  shift
  RC=0
  OUT="$(SYSTEM="$system" XDG_CONFIG_HOME="$WORK/config" PATH="$STUBS:$PATH" bash "$FUNC_FILE" "$@" 2>&1)" || RC=$?
}
# reset [LOCK_PID [STATE]]: the files to start from.
reset() {
  rm -f "$LOCK" "$STATE" "$WORK/calls"
  [[ -z "${1:-}" ]] || echo "$1" >"$LOCK"
  [[ -z "${2:-}" ]] || echo "$2" >"$STATE"
}
# process: start something to be stopped; sets PID.
process() {
  "$REAL_SLEEP" 60 >/dev/null 2>&1 &
  PID=$!
  STARTED+=("$PID")
}
alive() { kill -0 "$1" 2>/dev/null; }
# until_true COMMAND...: wait for it, five seconds at most.
until_true() {
  local tries=0
  until "$@" || [[ "$tries" -ge 50 ]]; do
    tries=$((tries + 1))
    "$REAL_SLEEP" 0.1
  done
}
sh -c 'exit 0' &
DEAD=$!
wait "$DEAD"

test_start "help_and_version"
run_caffeine Linux
assert_equals "0" "$RC" "no command exits 0"
assert_contains "caffeine <command>" "$OUT" "and shows the usage"
run_caffeine Linux help
assert_contains "Exit Codes (for query):" "$OUT" "so does help"
run_caffeine Linux --version
assert_contains "Caffeine version " "$OUT" "--version prints it"
run_caffeine Linux espresso
assert_equals "1" "$RC" "an unknown command exits 1"
assert_contains "Unknown command: espresso" "$OUT" "and is named"

# The daemon holds stdout, so run_caffeine returns once its loop has ended.
test_start "the_daemon_keeps_the_screen_awake_while_active"
reset
run_caffeine Linux daemon
assert_equals "0" "$RC" "linux: exits 0"
assert_contains "Caffeine daemon started (PID: " "$OUT" "says so"
assert_equals "sleep 5
xdg-screensaver reset
xset s reset
sleep 30" "$(cat "$WORK/calls")" "nothing while inactive, both resets while active"
assert_file_not_exists "$LOCK" "and removes its lockfile when it ends"
reset
run_caffeine MINGW64_NT-10.0 daemon
assert_equals "0" "$RC" "windows: exits 0"
assert_contains "SendWait('{F15}')" "$(cat "$WORK/calls")" "a key nobody uses is sent while active"
assert_equals "sleep 5 sleep 60" "$(grep '^sleep' "$WORK/calls" | paste -sd' ' -)" "once a minute"
assert_file_not_exists "$LOCK" "and its lockfile is removed"
reset
run_caffeine Darwin daemon
assert_contains "Using native caffeinate on macOS" "$OUT" "macOS needs none"
assert_file_exists "$LOCK" "but has a lockfile"

test_start "one_daemon_at_a_time"
reset "$$"
run_caffeine Linux daemon
assert_equals "0:[INFO] Caffeine daemon is already running (PID: $$)" "$RC:$OUT" "the running one is named"
reset "$DEAD"
run_caffeine Darwin daemon
assert_contains "Stale lockfile found. Removing..." "$OUT" "one that died is replaced"
assert_not_equals "$DEAD" "$(cat "$LOCK")" "with a new lockfile"

test_start "start_stop_and_toggle"
reset "$$" inactive
run_caffeine Linux start
assert_equals "0:[INFO] Screen will stay awake" "$RC:$OUT" "start"
assert_equals "active" "$(cat "$STATE")" "sets the state the daemon reads"
run_caffeine Linux status
assert_equals "0:[INFO] Caffeine daemon is running and keeping the screen awake" "$RC:$OUT" "status"
run_caffeine Linux query
assert_equals "0:" "$RC:$OUT" "query says it with the exit code"
run_caffeine Linux toggle
assert_equals "0:[INFO] Screen can now sleep:inactive" "$RC:$OUT:$(cat "$STATE")" "toggle stops it"
run_caffeine Linux status
assert_contains "running but not keeping the screen awake" "$OUT" "status"
run_caffeine Linux query
assert_not_equals "0" "$RC" "query"
run_caffeine Linux toggle
assert_equals "active" "$(cat "$STATE")" "and starts it again"
reset
run_caffeine Linux stop
assert_equals "0:[WARNING] Caffeine is not active" "$RC:$OUT" "nothing to stop"

test_start "start_without_a_daemon_starts_one"
reset
run_caffeine Linux start
assert_equals "0" "$RC" "exits 0"
assert_contains "Daemon not running. Starting daemon first..." "$OUT" "says so"
assert_contains "Caffeine daemon started" "$OUT" "and does"

test_start "without_a_daemon"
reset
run_caffeine Linux status
assert_equals "1:[INFO] Caffeine daemon is not running" "$RC:$OUT" "status exits 1"
run_caffeine Linux query
assert_equals "1:" "$RC:$OUT" "query exits 1"
run_caffeine Linux shutdown
assert_equals "1" "$RC" "shutdown exits 1"
assert_contains "Caffeine daemon is not running" "$OUT" "and says why"
reset "$DEAD" active
run_caffeine Linux status
assert_equals "1" "$RC" "one that died is not running"
assert_file_not_exists "$LOCK" "and its lockfile is removed"

test_start "shutdown_ends_the_daemon"
process
reset "$PID" active
run_caffeine Linux shutdown
assert_equals "0" "$RC" "exits 0"
assert_contains "Caffeine daemon stopped (PID: $PID)" "$OUT" "names it"
wait "$PID" 2>/dev/null
assert_equals "143" "$?" "it got a TERM"
assert_equals "" "$(ls "$CONFIG")" "both files are gone"

test_start "shutdown_of_a_daemon_that_ends_meanwhile"
reset "$$" active
RC=0
OUT="$(SYSTEM=Linux XDG_CONFIG_HOME="$WORK/config" PATH="$STUBS:$PATH" bash -c '
  source "$1"
  checks=0
  kill() { checks=$((checks + 1)); [[ "$checks" -eq 1 ]]; }
  caffeine shutdown' _ "$FUNC_FILE" 2>&1)" || RC=$?
assert_equals "1" "$RC" "exits 1"
assert_contains "Could not stop daemon process, removing lockfile" "$OUT" "says so"
assert_equals "" "$(ls "$CONFIG")" "and leaves no file"

test_start "macos_runs_caffeinate"
process
old="$PID"
reset "$$" "$old"
run_caffeine Darwin start
pid="$(cat "$STATE")"
assert_contains "Screen will stay awake (PID: $pid)" "$OUT" "start names the process"
until_true test -s "$WORK/calls"
assert_equals "caffeinate -d -i -s" "$(cat "$WORK/calls")" "no display, idle or system sleep"
wait "$old" 2>/dev/null
assert_equals "143" "$?" "the one before it is ended"
run_caffeine Darwin diagnostic
assert_contains "Caffeine State: Active (PID: $pid)" "$OUT" "diagnostic shows it"
run_caffeine Darwin toggle
assert_contains "Screen can now sleep (stopped PID: $pid)" "$OUT" "toggle ends it"
assert_equals "inactive" "$(cat "$STATE")" "and records it"
gone() { ! alive "$pid"; }
until_true gone
assert_true gone "the process is gone"

test_start "macos_when_caffeinate_is_not_running"
reset "$$" "$DEAD"
run_caffeine Darwin stop
assert_contains "No active caffeinate process found" "$OUT" "stop says so"
reset "$$"
run_caffeine Darwin stop
assert_contains "Caffeine is not active" "$OUT" "also without a state"
reset "$$" "$DEAD"
run_caffeine Darwin diagnostic
assert_contains "Caffeine State: Inactive" "$OUT" "diagnostic sees that it ended"
assert_equals "inactive" "$(cat "$STATE")" "and corrects the state"
reset "$$"
RC=0
OUT="$(SYSTEM=Darwin XDG_CONFIG_HOME="$WORK/config" PATH="$STUBS:$PATH" bash -c '
  source "$1"
  checks=0
  kill() { checks=$((checks + 1)); [[ "$checks" -eq 1 ]]; }
  caffeine start' _ "$FUNC_FILE" 2>&1)" || RC=$?
assert_equals "1:[ERROR] Failed to start caffeinate process" "$RC:$OUT" "a caffeinate that ends at once is a failure"

test_start "diagnostic_lists_the_tools"
reset "$$" active
run_caffeine Linux diagnostic
assert_contains "Operating System: linux" "$OUT" "the system"
assert_contains "Config Directory: $CONFIG" "$OUT" "the folder"
assert_contains "Daemon Status: Running (PID: $$)" "$OUT" "the daemon"
assert_contains "Caffeine State: Active" "$OUT" "the state"
assert_contains "  xdg-screensaver: Found
  xset: Found" "$OUT" "linux"
run_caffeine CYGWIN_NT-10.0 diagnostic
assert_contains "  PowerShell: Found" "$OUT" "windows"
reset
run_caffeine Darwin diagnostic
assert_contains "Daemon Status: Not Running" "$OUT" "or that it is not running"
assert_contains "  caffeinate: " "$OUT" "macos"

test_start "an_unknown_system_is_refused"
reset
for command in daemon start stop; do
  run_caffeine Plan9 "$command"
  assert_equals "1" "$RC" "$command exits 1"
  assert_contains "Unsupported operating system" "$OUT" "and says why"
done

test_start "the_config_folder_is_created"
rm -rf "$CONFIG"
run_caffeine Darwin daemon
assert_file_exists "$LOCK" "on the first start"

print_summary
