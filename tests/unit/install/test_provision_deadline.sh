#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# run_provision (install/lib/provision.sh) past its deadline: the installer
# stops waiting after DOTFILES_READY_SECONDS, whatever a script is doing, and
# the scripts go on in the background, are recorded, and are never run twice
# at once. A setup used to take as long as its slowest download.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/provision-deadline.XXXXXX")"
SRC="$WORK/src"
PROV="$SRC/install/provision"
RUNS="$WORK/runs"
STUBS="$WORK/stubs"
export XDG_STATE_HOME="$WORK/state"
STATE="$XDG_STATE_HOME/dot/provision"
mkdir -p "$PROV" "$STUBS"
# Whatever a test leaves waiting ends when $WORK/go appears, or by itself.
trap 'touch "$WORK/go"; sleep 0.5; rm -rf "${WORK:?}"' EXIT

# stub <name> <body>: a command first on PATH.
stub() {
  printf '#!/bin/sh\n%s\n' "$2" >"$STUBS/$1"
  chmod +x "${STUBS:?}/$1"
}
stub chezmoi "echo \"\$*\" >>'$WORK/chezmoi.calls'; cat"
# shellcheck disable=SC2016 # the stubs expand these
stub uname '[ "$1" = -s ] && echo "${FAKE_OS:-Linux}" && exit; exec /usr/bin/uname "$@"'
export PATH="$STUBS:$PATH"
source "$REPO_ROOT/lib/dot/provision-state.sh"

# script <file> <body>: a provisioning script that logs its name, then <body>.
script() {
  printf '#!/usr/bin/env bash\necho "%s" >>"%s"\n%s\n' "${1%%.*}" "$RUNS" "$2" >"$PROV/$1"
}
# held: a body that waits for $WORK/go (30 s at most).
held() { printf 'i=0; until [ -e "%s/go" ]; do i=$((i + 1)); [ $i -lt 300 ] || exit 9; sleep 0.1; done' "$WORK"; }

# provision <seconds> [args]: run_provision with that deadline.
provision() {
  local ready="$1" started
  shift
  started="$(date +%s)"
  OUT="$(SECONDS=0 && source "$REPO_ROOT/install/lib/provision.sh" && DOTFILES_READY_SECONDS="$ready" run_provision "$SRC" "$@" 2>&1 </dev/null)"
  RC=$?
  TOOK=$(($(date +%s) - started))
}
# finished: wait until the run in the background has ended (2 min at most: it
# takes a second, but a machine with the whole suite on it took over 20).
finished() {
  local i
  for ((i = 0; i < 1200; i++)); do
    provision_running "$STATE" || return 0
    sleep 0.1
  done
  return 1
}
fresh() {
  touch "$WORK/go"
  finished
  rm -rf "${PROV:?}"/run_on* "${STATE:?}"
  rm -f "$WORK/go" "$WORK/chezmoi.calls" "$RUNS"
}

test_start "a_slow_script_does_not_hold_the_setup"
script run_onchange_10-linux-packages.sh 'echo "first one done"'
script run_onchange_15-ai-cli-tools.sh "$(held)"
script run_onchange_30-last.sh 'exit 0'
# The first script must end before the deadline. Where the machine was too
# busy for that, it says nothing about the setup: ask again with more time.
for ready in 8 60; do
  provision "$ready"
  [[ "$OUT" != *"first one done"* ]] || break
  [[ "$ready" == 60 ]] || fresh
done
assert_equals "0" "$RC" "the setup goes on"
assert_true "((TOOK <= ready + 7))" "after its deadline, not the script's end (${TOOK}s)"
assert_contains "first one done" "$OUT" "what was done by then is shown"
assert_contains "ai-cli-tools, last" "$OUT" "and what is left is named"
assert_contains "dot doctor" "$OUT" "with how to follow it"
assert_contains "dot sync" "$OUT" "and what to run once it has ended"
assert_true "provision_running '$STATE'" "the rest is still running"

test_start "the_rest_is_installed_and_recorded"
touch "$WORK/go"
assert_true "finished" "it ends once the script does"
assert_equals "0" "$(cat "$STATE/result")" "with success"
assert_equals "" "$(provision_left "$STATE")" "nothing is left"
assert_file_contains "$RUNS" "run_onchange_30-last" "the scripts behind the slow one ran too"
assert_equals "3" "$(grep -c . "$STATE/hashes")" "every success is recorded"
provision 5
assert_equals "3" "$(grep -c . "$RUNS")" "so the next setup runs none of them again"

test_start "a_failure_in_the_background_is_kept"
fresh
script run_onchange_10-linux-packages.sh "$(held); exit 7"
script run_onchange_30-last.sh 'exit 0'
provision 1
assert_equals "0" "$RC" "it failed after the setup stopped waiting"
touch "$WORK/go"
finished
assert_equals "1" "$(cat "$STATE/result")" "the run failed"
assert_equals "linux-packages (exit 7)" "$(provision_failed "$STATE")" "and says what"
provision 5
assert_equals "run_onchange_10-linux-packages" "$(tail -n 1 "$RUNS")" "the next setup tries it again"

test_start "a_failure_before_the_deadline_is_named_at_the_hand_over"
fresh
script run_onchange_10-linux-packages.sh 'exit 7'
script run_onchange_30-last.sh "$(held)"
provision 3
assert_equals "0" "$RC" "the installer goes on to make a working shell"
assert_contains "Not installed: linux-packages (exit 7)" "$OUT" "and the failure is named"

test_start "closing_the_terminal_does_not_end_it"
fresh
script run_onchange_10-linux-packages.sh "$(held)"
provision 1
read -r pid _ <"$STATE/run"
# shellcheck disable=SC2046 # one PID per word
kill -HUP "$pid" $(pgrep -P "$pid")
sleep 0.3
assert_true "provision_running '$STATE'" "a hang-up is ignored"
touch "$WORK/go"
finished
assert_equals "0" "$(cat "$STATE/result" 2>/dev/null)" "and it finishes"

test_start "a_second_setup_follows_the_first"
fresh
script run_onchange_10-linux-packages.sh "$(held); echo 'end of the first'"
provision 1
provision 1
assert_equals "0" "$RC" "it does not wait longer than its own deadline"
assert_equals "1" "$(grep -c . "$RUNS")" "and starts nothing twice"
assert_contains "following it" "$OUT" "and says why"
script run_onchange_30-new.sh 'exit 0'
(sleep 1 && touch "$WORK/go") &
provision 20
wait
assert_contains "end of the first" "$OUT" "it shows what the first one prints"
assert_equals "run_onchange_10-linux-packages run_onchange_30-new" "$(paste -sd' ' "$RUNS")" \
  "then runs what is new since"

test_start "two_setups_started_together_run_nothing_twice"
fresh
script run_onchange_10-linux-packages.sh 'echo "start" >>"'"$WORK"'/order"; sleep 1; echo "end" >>"'"$WORK"'/order"'
for _ in 1 2 3; do
  (provision 20 && echo "$RC" >>"$WORK/codes") &
done
wait
assert_equals "0 0 0" "$(paste -sd' ' "$WORK/codes")" "none takes another's start for its own failure"
assert_equals "start end" "$(paste -sd' ' "$WORK/order")" "one runs it, the others follow and find it done"
assert_file_not_exists "$STATE/claim" "and none leaves its claim"
ln -s "$$" "$STATE/claim"
script run_onchange_30-new.sh 'exit 0'
provision 1
assert_equals "0:start" "$RC:$(head -n 1 "$WORK/order")" "one that is still starting holds nobody past the deadline"
assert_contains "Another setup is starting" "$OUT" "and is named"
assert_equals "1" "$(grep -c . "$RUNS")" "nothing ran beside it"
rm -f "$STATE/claim"
bash -c 'ln -s "$$" "$1"' _ "$STATE/claim"
provision 5
assert_equals "run_onchange_30-new" "$(tail -n 1 "$RUNS")" "one that died while starting holds nobody"

test_start "zero_waits_for_everything"
fresh
script run_onchange_10-linux-packages.sh 'sleep 2; echo waited'
provision 0
assert_contains "waited" "$OUT" "there is no deadline"
assert_equals "0" "$(cat "$STATE/result")" "the run has ended"
fresh
script run_onchange_10-linux-packages.sh 'echo done'
provision soon
assert_equals "0" "$RC" "a value that is no number is the default"

# chezmoi allows one run at a time, and the installer applies the dotfiles
# again as soon as it stops waiting.
test_start "a_deadline_that_is_no_number_is_the_default"
for bad in 1x x1; do
  fresh
  script run_onchange_10-linux-packages.sh 'exit 0'
  provision "$bad"
  assert_equals "0|run_onchange_10-linux-packages" "$RC|$(cat "$RUNS")" "'$bad': the setup runs"
  assert_not_contains "$bad" "$OUT" "and does not stumble over it"
done

if [[ "$(id -u)" != 0 ]]; then
  test_start "a_state_that_cannot_be_written_holds_nobody"
  fresh
  script run_onchange_10-linux-packages.sh 'exit 0'
  mkdir -p "$STATE"
  chmod 500 "${STATE:?}"
  provision 4
  chmod 700 "${STATE:?}"
  assert_not_contains "Another setup is starting" "$OUT" "there is no other setup to wait for"
fi

test_start "templates_are_rendered_before_anything_runs"
fresh
script run_onchange_10-linux-packages.sh "cp '$WORK/chezmoi.calls' '$WORK/calls.then'"
script run_onchange_30-last.sh.tmpl 'exit 0'
provision 5
assert_equals "0" "$RC" "both ran"
assert_equals "1 1" "$(grep -c . "$WORK/calls.then") $(grep -c . "$WORK/chezmoi.calls")" "chezmoi was done before the first script"

test_start "another_process_with_the_old_pid_is_not_the_setup"
fresh
mkdir -p "$STATE"
echo "$$ $(provision_born "$$")" >"$STATE/run"
assert_true "provision_running '$STATE'" "the process that wrote it is"
echo "$$ long ago" >"$STATE/run"
assert_false "provision_running '$STATE'" "one started at another time is not"
# A Mac has no /proc, and its ps ends the time with spaces: read back from the
# file without them, the setup took its own run for another process's.
stub ps 'echo "Mon Dec 28 17:39:22 2026    "'
export _PROVISION_ROOT="$WORK/no-proc"
echo "$$ $(provision_born "$$")" >"$STATE/run"
assert_true "provision_running '$STATE'" "also by macOS's ps"
echo "$$ Mon Dec 28 17:39:23 2026" >"$STATE/run"
assert_false "provision_running '$STATE'" "a second later is another process"
unset _PROVISION_ROOT
rm -f "${STUBS:?}/ps"
echo "none" >"$STATE/run"
assert_false "provision_running '$STATE'" "nor is no process at all"
echo "-1" >"$STATE/run" # kill -0 -1 means every process, and succeeds
assert_false "provision_running '$STATE'" "nor what is no PID"
rm -rf "${STATE:?}"
assert_false "provision_running '$STATE'" "nor a machine that never ran one"
assert_equals "" "$(provision_left "$STATE")$(provision_failed "$STATE")" "which has nothing left or failed"

# ── the password ────────────────────────────────────────────────────────
# shellcheck disable=SC2016 # the stub expands these
stub id '[ "$1" = -u ] && echo "${FAKE_ID:-1000}" && exit; exec /usr/bin/id "$@"'
stub sudo "echo \"sudo \$*\" >>'$WORK/sudo.calls'; [ \"\$1\" = -n ] && exit \"\$SUDO_ASKS\"; sleep 2"
cat >"$WORK/ask.sh" <<EOF
source "$REPO_ROOT/install/lib/provision.sh"
SECONDS=0 _PROVISION_DEADLINE=\${READY:-100} _PROVISION_SUDO=0
_provision_ask_password "$WORK/ask"
echo "deadline \$((_PROVISION_DEADLINE >= 102 ? 102 : _PROVISION_DEADLINE)) sudo \$_PROVISION_SUDO"
EOF
cat >"$WORK/in-terminal.py" <<'EOF'
import os, pty, sys
sys.exit(os.waitstatus_to_exitcode(pty.spawn(sys.argv[1:])))
EOF
mkdir -p "$WORK/ask"
NO_BREW="$(path_without "$WORK/nobrew" brew)"
# asked <os> <user id> <sudo -n's status> <packages planned> [pipe]: the
# deadline _provision_ask_password leaves of 100, at a terminal or in a pipe.
asked() {
  local run=(/usr/bin/env bash "$WORK/ask.sh")
  : >"$WORK/sudo.calls"
  printf 'run_onchange_10-%s-packages.sh\n' "$4" >"$WORK/ask/plan"
  [[ "${5:-tty}" != tty ]] || run=(python3 "$WORK/in-terminal.py" "${run[@]}")
  FAKE_OS="$1" FAKE_ID="$2" SUDO_ASKS="$3" PATH="$STUBS:$NO_BREW" "${run[@]}" 2>&1 </dev/null | tr -d '\r' | tail -n 1
}

if command -v python3 >/dev/null 2>&1; then
  test_start "the_password_is_asked_first_and_its_time_not_counted"
  assert_equals "deadline 102 sudo 1" "$(asked Linux 1000 1 linux)" "Linux: the two seconds it took are added"
  assert_equals "sudo -n true|sudo -v" "$(paste -sd'|' "$WORK/sudo.calls")" "sudo asks once"
  assert_equals "deadline 102 sudo 1" "$(asked Darwin 1000 1 darwin)" "a Mac without Homebrew, for its installer"
  assert_equals "deadline 0 sudo 1" "$(READY=0 asked Linux 1000 1 linux)" "no deadline stays none"

  test_start "no_password_is_asked_when_none_is_needed"
  assert_equals "deadline 100 sudo 0" "$(asked Linux 0 1 linux)" "root"
  assert_equals "deadline 100 sudo 0" "$(asked Linux 1000 0 linux)" "sudo without a password"
  assert_equals "deadline 100 sudo 0" "$(asked Linux 1000 1 darwin)" "no packages to install"
  assert_equals "deadline 100 sudo 0" "$(asked Darwin 1000 1 linux)" "nor on a Mac"
  assert_equals "deadline 100 sudo 0" "$(asked FreeBSD 1000 1 linux)" "a system with neither"
  assert_equals "deadline 100 sudo 0" "$(asked Linux 1000 1 linux pipe)" "nobody at a terminal"
  assert_equals "" "$(cat "$WORK/sudo.calls")" "and sudo is not run at all"
fi

test_start "the_password_is_kept_while_the_run_lasts"
stub sleep 'exit 0'
mkdir -p "$WORK/running"
stub sudo "echo \"\$*\" >>'$WORK/kept'; [ \"\$(grep -c . '$WORK/kept')\" -lt 3 ] || rmdir '$WORK/running'"
(hash -r && source "$REPO_ROOT/install/lib/provision.sh" && _provision_keep_sudo "$WORK/running")
assert_equals "-n -v|-n -v|-n -v" "$(paste -sd'|' "$WORK/kept")" "until its directory is gone"
rm -f "${STUBS:?}/sleep"
# started <1 when a password was given, else 0>: whether a run keeps it.
started() {
  mkdir -p "$WORK/start"
  rm -f "$WORK/keeping"
  (
    source "$REPO_ROOT/install/lib/provision.sh"
    _provision_prepare() { :; }
    _provision_ask_password() { _PROVISION_SUDO="$SUDO_GIVEN"; }
    _provision_keep_sudo() { : >"$WORK/keeping"; }
    _provision_all() { sleep 0.5; }
    SUDO_GIVEN="$1" _provision_start "$WORK" "" "$WORK/start"
    wait "$_PROVISION_PID"
  )
  [[ ! -e "$WORK/keeping" ]] || echo kept
}
assert_equals "kept" "$(started 1)" "a run that was given one keeps it"
assert_equals "" "$(started 0)" "and one that was not does not ask sudo"

test_summary
