#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The caffeine daemon, in bash and zsh: it starts once, keeps the state it is
# given, and shutdown stops it and not the shell that asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

CAFFEINE="$REPO_ROOT/defaults/.chezmoitemplates/functions/misc/caffeine.sh"
SANDBOX="$(mktemp -d)"
# A daemon ends by itself once its state file is gone.
trap 'rm -rf "${SANDBOX:?}"' EXIT
mkdir -p "$SANDBOX/bin"
for tool in xdg-screensaver xset caffeinate; do
  printf '#!/bin/sh\necho "%s $*" >>"$POKES"\n' "$tool" >"${SANDBOX:?}/bin/$tool"
  chmod +x "${SANDBOX:?}/bin/$tool"
done

# caffeinated <shell> <os> <code>: run code with caffeine loaded for that OS
# and a config folder of its own. The output goes through a file: a daemon
# holds on to a pipe for as long as it lives.
caffeinated() {
  local config
  config="$(mktemp -d "$SANDBOX/config.XXXXXX")"
  # shellcheck disable=SC2016
  env -i "${TRACE_ENV[@]}" HOME="$config" XDG_CONFIG_HOME="$config" POKES="$config/pokes" PATH="$SANDBOX/bin:/usr/bin:/bin" \
    "$(command -v "$1")" -c '. "$1"; CAFFEINE_OS="$2"; eval "$3"' caffeine-test "$CAFFEINE" "$2" "$3" >"$config/out" 2>&1
  sed 's/PID: [0-9]*/PID: N/' "$config/out"
}

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); fi

for sh in "${shells[@]}"; do
  test_start "daemon_${sh}_starts_once"
  assert_equals "[INFO] Caffeine daemon started (PID: N)
[INFO] Caffeine daemon is already running (PID: N)
[INFO] Caffeine daemon is running but not keeping the screen awake
again=0 status=2 query=2" \
    "$(caffeinated "$sh" linux 'caffeine daemon; caffeine daemon; printf "again=$? " >"$HOME/again"; caffeine status; s=$?; cat "$HOME/again"; (exit $s); echo "status=$? query=$(caffeine query; echo $?)"
      rm -f "$CAFFEINE_STATEFILE"')" \
    "the second start finds the first"

  test_start "daemon_${sh}_start_is_kept"
  assert_equals "active" \
    "$(caffeinated "$sh" linux 'caffeine start >/dev/null; sleep 0.3; cat "$CAFFEINE_STATEFILE"; rm -f "$CAFFEINE_STATEFILE"')" \
    "starting the daemon does not undo the start"

  test_start "daemon_${sh}_shutdown"
  assert_equals "[INFO] Screen can now sleep
[INFO] Caffeine daemon stopped (PID: N)
0 gone
[INFO] Caffeine daemon is not running" \
    "$(caffeinated "$sh" linux 'caffeine daemon >/dev/null; pid="$(cat "$CAFFEINE_LOCKFILE")"
      caffeine shutdown; echo "$? $(sleep 0.3; kill -0 "$pid" 2>/dev/null || echo gone)"
      caffeine status')" \
    "shutdown stops the daemon, and the shell goes on"

  test_start "daemon_${sh}_shutdown_macos"
  assert_contains "still here" \
    "$(caffeinated "$sh" macos 'caffeine daemon >/dev/null; caffeine shutdown; echo "still here"')" \
    "without a daemon there is nothing to stop but the shell itself"
done

test_start "daemon_is_silent_when_its_state_goes_while_it_reads"
# cat takes the file away first, as a shutdown at that moment does.
assert_equals "ended" "$(caffeinated bash linux 'caffeine_ensure_config_dir; sleep() { :; }
  cat() { [[ "$1" != "$CAFFEINE_STATEFILE" ]] || command rm -f "$1"; command cat "$@"; }
  caffeine daemon >/dev/null; wait
  for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -e "$CAFFEINE_LOCKFILE" ]] && command sleep 0.1; done
  [[ -e "$CAFFEINE_LOCKFILE" ]] || echo ended')" "it ends and prints no error"

test_start "daemon_pokes_while_active"
assert_equals "xdg-screensaver reset
xset s reset" "$(caffeinated bash linux 'caffeine_ensure_config_dir
  sleep() { [[ "$1" == 30 ]] && command rm -f "$CAFFEINE_STATEFILE"; [[ "$1" != 5 ]] || echo active >"$CAFFEINE_STATEFILE"; }
  caffeine daemon >/dev/null; wait
  for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -e "$CAFFEINE_LOCKFILE" ]] && command sleep 0.1; done
  cat "$POKES"')" "an active state resets the screensaver, and the daemon ends with its state file"

test_start "unknown_command"
assert_contains "[ERROR] Unknown command: nap" "$(caffeinated bash linux 'caffeine nap')" "it is named"
assert_contains "rc=1" "$(caffeinated bash linux 'caffeine nap; echo "rc=$?"')" "and refused"

test_start "daemon_unsupported_os"
assert_equals "[ERROR] Unsupported operating system
1" "$(caffeinated bash unknown 'caffeine daemon; echo $?')" "an unknown system is refused"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
