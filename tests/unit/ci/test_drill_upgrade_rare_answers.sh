#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # expanded by the inner bash
# tools/ci/drill-upgrade.sh where its machine answers badly: each function runs
# alone, with stand-ins for gh, launchctl and sleep. No step of the drill runs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# part NAMES SCRIPT: SCRIPT with those functions of the drill, and nothing else of it.
part() { with_functions tools/ci/drill-upgrade.sh "fail same sha256_of $1" "$2"; }

test_start "a_release_is_pinned_once_and_only_when_github_vouches_for_it"
gh_says='REPO=me/it PINS="$HOME/pins"; : >"$PINS"
  gh() {
    printf "%s\n" "$1 $2 ${3##*/}" >>"$HOME/asked"
    case "$1" in
      release) [[ "$*" == "release download v1.2.3 --repo me/it --pattern $7 --dir $9" ]] && echo "is $7" >"$9/$7" ;;
      attestation) [[ "${FORGED:-}" != "${3##*/}" ]] ;;
    esac
  }
  export TMPDIR="$HOME/tmp"; mkdir "$TMPDIR"; '
part pin "$gh_says"'main() { pin 1.2.3; pin 1.2.3; }; main; cat "$PINS"; ls -A "$TMPDIR"'
want="$(for f in dot-1.2.3.tar.gz dotfiles-install-1.2.3.sh; do
  printf '%s  %s\n' "$(echo "is $f" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)" "$f"
done)"
assert_equals "0|$want" "$RC|$OUT" "both files, each once, and nothing is left behind"
part pin "$gh_says"'FORGED=dot-1.2.3.tar.gz; pin 1.2.3'
assert_equals "1|" "$RC|$OUT$(cat "$H/pins")" "a file GitHub does not vouch for ends it, and is not pinned"
part pin "$gh_says"'pin "1.2.3;x"'
assert_equals "2|drill: --pin takes a version, X.Y.Z" "$RC|$OUT" "and only a version is looked up"
part "pin main" 'pin() { echo "pin <$1>"; }; prepare() { echo prepared; }; main --pin 1.2.3; main --pin; echo $?'
assert_equals "0|pin <1.2.3>
pin <>
0" "$RC|$OUT" "--pin starts no drill"

test_start "a_doctor_without_a_report_shows_what_it_said"
part ask_doctor 'WORK="$HOME"; login() { echo "no such command" >"$WORK/now.err"; echo oops >"$WORK/now.json"; }; ask_doctor now'
assert_equals "1" "$RC" "it fails"
assert_contains "no such command
drill: dot doctor --json gave no report" "$OUT" "with its own words first"

test_start "a_setup_that_does_not_end_is_named"
# Unset first, SECONDS is a plain number that only this sleep moves. As the clock
# of bash it also counts a second that ends meanwhile, and a busy machine said 301.
part settle 'unset SECONDS; SECONDS=0; provision_state_dir() { echo state; }; provision_left() { echo "neovim in $1"; }
  n=0; provision_running() { n=$((n + 1)); ((n < 4)); }; sleep() { SECONDS=$((SECONDS + 100)); }
  settle; echo "settled after $SECONDS"'
assert_equals "0|settled after 300" "$RC|$OUT" "it waits while there is time"
part settle 'unset SECONDS; SECONDS=0; provision_state_dir() { echo state; }; provision_left() { echo "neovim in $1"; }
  provision_running() { :; }; sleep() { SECONDS=$((SECONDS + 100)); }; settle'
assert_equals "1|drill: still installing after 300s: neovim in state" "$RC|$OUT" "then it says what is left"

test_start "a_used_machine_is_not_installed_on"
part step_install 'mkdir .dotfiles; WAY=clone; install_with_clone() { echo installed; }; step_install'
assert_equals "1|drill: there is a dot here already: this is not a fresh machine" "$RC|$OUT" "a checkout is enough"

test_start "a_launchd_job_that_does_not_stay_up_or_end_is_told"
launchd='sleep() { :; }; id() { echo 501; }; mkdir -p Library/LaunchAgents
  launchctl() { [[ "$1" != print ]] || printf "\truns = 3\n\tstate = %s\n\tlast exit code = 78\n" "$STATE"; }
  agent() { echo "$1" >Library/LaunchAgents/com.sebastienrousseau.job.plist; }; '
jobs="launchd_field run_job_launchd"
part "$jobs" "$launchd"'agent "<key>KeepAlive</key>"; STATE=waiting; run_job_launchd job; STATE=running; run_job_launchd job'
assert_equals "0|78, not running
0" "$RC|$OUT" "a service has to run"
part "$jobs" "$launchd"'agent none; STATE=running; run_job_launchd job'
assert_equals "0|still running after 60s" "$RC|$OUT" "a job has to end"

test_start "both_drills_list_their_steps_without_a_disposable_machine"
part_of_day() { with_functions tools/ci/drill-day.sh main 'STEPS="one two"; unset GITHUB_ACTIONS DRILL_DISPOSABLE; main --list; echo "$?"'; }
part_of_day
assert_equals "0|one
two
0" "$RC|$OUT" "one to a line"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
