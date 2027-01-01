#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# The background jobs in `dot doctor` (plugins/doctor/libexec/diagnose/jobs.sh): quiet when all
# is well, and for a job that is not, what is wrong with the command that
# repairs it. The whole way, from the job to the report of `dot doctor`, is
# tests/integration/test_upgraded_home.sh; that no job is left out,
# test_doctor_jobs_complete.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-doctor-jobs.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
AGENTS="$WORK/home/Library/LaunchAgents" UNITS="$WORK/home/.config/systemd/user" GUI="gui/$(id -u)"
mkdir -p "$AGENTS" "$UNITS" "$WORK/bin"
printf '#!/bin/sh\necho x >>"%s/asked"\ncat "%s/answer"\n' "$WORK" "$WORK" |
  tee "$WORK/bin/launchctl" >"$WORK/bin/systemctl"
printf '#!/bin/sh\n' >"$WORK/home/program"
chmod +x "${WORK:?}/bin/launchctl" "${WORK:?}/bin/systemctl" "${WORK:?}/home/program"

# jobs_say OS ANSWER: what doctor says when launchctl or systemctl says ANSWER.
jobs_say() {
  : >"$WORK/asked"
  printf '%b' "$2" >"$WORK/answer"
  env -u XDG_STATE_HOME -u XDG_CONFIG_HOME HOME="$WORK/home" DOT_SYSTEM_OS="$1" \
    DOT_LAUNCHCTL="$WORK/bin/launchctl" DOT_SYSTEMCTL="$WORK/bin/systemctl" "$BASH" -c '
    set -euo pipefail
    _section() { echo "== $1"; }
    _warn() { echo "warn $1: $2"; }
    _fail() { echo "fail $1: $2"; }
    pretty_path() { local t="~"; printf "%s" "${1/#$HOME/$t}"; }
    source "$1/plugins/doctor/libexec/diagnose/jobs.sh"
    _doctor_jobs' _ "$REPO_ROOT" 2>&1
}
agent() { # NAME PROGRAM
  printf '<plist><dict>\n<key>ProgramArguments</key>\n<array>\n\t<string>%s</string>\n\t<string>x</string>\n</array>\n<key>StandardErrorPath</key>\n<string>%s/home/log</string>\n</dict></plist>\n' \
    "$2" "$WORK" >"$AGENTS/com.sebastienrousseau.$1.plist"
}
unit() { # FILE PROGRAM
  printf '[Service]\nExecStart=%s x\n' "$2" >"$UNITS/$1"
}
# shown ID ENABLED ACTIVE RESULT CODE: one block of `systemctl show`.
shown() {
  printf 'Id=%s\\nUnitFileState=%s\\nActiveState=%s\\nResult=%s\\nExecMainStatus=%s\\n\\n' "$@"
}

test_start "no_jobs_no_questions"
assert_equals "" "$(jobs_say Darwin "")$(jobs_say Linux "")" "nothing is said"
assert_equals "" "$(cat "$WORK/asked")" "and nobody is asked"

agent ollama "$WORK/home/program"
agent dot-theme-auto "$WORK/home/program"
runs='77\t0\tcom.sebastienrousseau.ollama\n'
theme='\tcom.sebastienrousseau.dot-theme-auto\n'
test_start "macos_all_well_is_quiet"
assert_equals "" "$(jobs_say Darwin "$runs-\t0$theme")" "one that waits and one that runs"
assert_equals 1 "$(grep -c x "$WORK/asked")" "launchctl is asked once for all"
assert_equals "" "$(jobs_say Darwin "$runs-\t-15$theme")" "one that was told to stop"
assert_equals "" "$(jobs_say Darwin "77\t1\tcom.sebastienrousseau.ollama\n-\t0$theme")" \
  "one that failed once and runs again"

test_start "macos_each_fault_has_its_repair"
assert_equals "== Background Jobs
warn dot-theme-auto: not running. Start it: launchctl bootstrap $GUI ~/Library/LaunchAgents/com.sebastienrousseau.dot-theme-auto.plist" \
  "$(jobs_say Darwin "$runs")" "not loaded"
assert_equals "== Background Jobs
warn dot-theme-auto: its last run failed (exit 78); the log: ~/log. Run it again: launchctl kickstart $GUI/com.sebastienrousseau.dot-theme-auto" \
  "$(jobs_say Darwin "$runs-\t78$theme")" "failed"
agent dot-theme-auto "$WORK/home/gone"
assert_equals "== Background Jobs
fail dot-theme-auto: does nothing: its program is gone (~/gone). Repair: dot config apply" \
  "$(jobs_say Darwin "$runs-\t0$theme")" "its program is gone"

test_start "macos_a_program_still_being_installed_is_no_fault"
setup="$WORK/home/.local/state/dot/provision"
mkdir -p "$setup"
echo "$$ $(source "$REPO_ROOT/lib/dot/provision-state.sh" && provision_born "$$")" >"$setup/run"
assert_equals "== Background Jobs
warn dot-theme-auto: waits for its program, which is being installed in the background (~/gone)" \
  "$(jobs_say Darwin "$runs-\t0$theme")" "while the setup runs"
echo 0 >"$setup/result"
assert_contains "fail dot-theme-auto: does nothing: its program is gone" \
  "$(jobs_say Darwin "$runs-\t0$theme")" "but once it has ended"
rm -r "${setup:?}"

test_start "macos_an_ollama_that_was_never_installed_is_no_fault"
agent dot-theme-auto "$WORK/home/program"
agent ollama "$WORK/home/.local/share/mise/shims/ollama"
assert_equals "== Background Jobs
warn ollama: has no program to run: Ollama is not installed. Install it: dot ai install ollama" \
  "$(jobs_say Darwin "-\t78\tcom.sebastienrousseau.ollama\n-\t0$theme")" "a Mac with a minimal setup"
agent ollama "$WORK/home/program"

for name in corralctl dot-maintenance pueued; do unit "$name.service" "%h/program"; done
unit ssh-agent.service "$WORK/home/gone"
: >"$UNITS/corralctl.timer"
: >"$UNITS/dot-maintenance.timer"
timer_on="$(shown corralctl.timer enabled active success "")"
test_start "linux_all_well_is_quiet"
well="$(shown ssh-agent.service disabled inactive success 0)$(shown pueued.service enabled active success 0)"
well="$well$(shown corralctl.service disabled inactive success 0)$timer_on"
assert_equals "" "$(jobs_say Linux "$well")" "a unit that nothing starts is not looked at"
assert_equals 1 "$(grep -c x "$WORK/asked")" "systemctl is asked once for all"
assert_equals "" "$(jobs_say Linux "")" "no systemd for this user"

test_start "linux_each_fault_has_its_repair"
mkdir -p "$WORK/home/.local/state/dot/system"
echo daily >"$WORK/home/.local/state/dot/system/schedule"
stopped="$(shown dot-maintenance.timer enabled inactive success "")"
assert_equals "== Background Jobs
warn corralctl: its last run failed (exit-code, exit 3); the log: journalctl --user -u corralctl.service. Run it again: systemctl --user restart corralctl.service
warn dot-maintenance: not scheduled any more. Start it: dot system schedule set daily" \
  "$(jobs_say Linux "$(shown corralctl.service disabled failed exit-code 3)$timer_on$stopped")" \
  "a run that failed, and a timer that stopped"
unit dot-maintenance.service "$WORK/home/gone"
scheduled="$(shown dot-maintenance.service static inactive success 0)$(shown dot-maintenance.timer enabled active success "")"
assert_equals "== Background Jobs
fail dot-maintenance: does nothing: its program is gone (~/gone). Repair: dot system schedule set daily" \
  "$(jobs_say Linux "$scheduled")" "a program that is gone"

test_start "the_last_update_that_failed_is_reported"
rm -rf "${UNITS:?}"
state="$WORK/home/.local/state/dot/config/update"
mkdir -p "$state"
for status in "" 0 rubbish; do
  printf '%s\n' "$status" >"$state/last.status"
  assert_equals "" "$(jobs_say Linux "")" "not for a status of '$status'"
done
echo 1 >"$state/last.status"
assert_equals "== Background Jobs
warn dotfiles update: the last one failed (exit 1). Try again: dot config update" \
  "$(jobs_say Linux "")" "seen on the terminal"
echo "dial tcp" >"$state/last.log"
assert_contains "(exit 1); the log: ~/.local/state/dot/config/update/last.log. Try" \
  "$(jobs_say Linux "")" "in the background: with the log"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
