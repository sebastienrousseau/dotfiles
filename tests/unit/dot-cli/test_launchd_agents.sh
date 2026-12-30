#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# lib/dot/launchd.sh with a stand-in for launchctl: a job is loaded once the
# old copy is gone, a refusal is tried again, and one that stays is reported
# with what to run. No agent of this computer is asked for or touched.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# In the home: "asks" is how often `print` still finds the job, "refusals" how
# often `bootstrap` fails. Calls and pauses are written down in "calls".
start='id() { echo 501; }; sleep() { echo "sleep $1" >>calls; }; DOT_LAUNCHCTL=control DOT_LAUNCHD_INTERVAL=7
  less() { local left; left="$(cat "$1" 2>/dev/null || echo 0)"; ((left > 0)) || return 1; echo $((left - 1)) >"$1"; }
  control() {
    echo "$*" >>calls
    case "$1" in
      print) less asks ;;
      bootstrap) ! less refusals || { echo "first line"; echo "5: Input/output error"; return 5; } ;;
      bootout) return 3 ;;
    esac
  }
  said() { rc=0; "$@" || rc=$?; echo "status $rc"; cat calls; }; '

test_start "a_job_that_is_gone_is_loaded_at_once"
with_lib lib/dot/launchd.sh "$start"'said dot_launchd_load com.example /p.plist'
assert_equals "0|status 0
bootout gui/501/com.example
print gui/501/com.example
bootstrap gui/501 /p.plist" "$RC|$OUT" "without a pause"

test_start "a_job_that_lingers_is_waited_for"
with_lib lib/dot/launchd.sh "$start"'echo 2 >asks; said dot_launchd_unload com.example'
assert_equals "0|status 0
bootout gui/501/com.example
print gui/501/com.example
sleep 7
bootout gui/501/com.example
print gui/501/com.example
sleep 7
bootout gui/501/com.example
print gui/501/com.example" "$RC|$OUT" "and asked to go each time"
with_lib lib/dot/launchd.sh "$start"'echo 99 >asks; DOT_LAUNCHD_TRIES=2; said dot_launchd_unload com.example'
assert_equals "0|status 1" "$RC|$(head -n 1 <<<"$OUT")" "one that stays is a failure"
assert_equals "2" "$(grep -c sleep <<<"$OUT")" "after as many tries as allowed"

test_start "a_refusal_is_tried_again_and_then_reported"
with_lib lib/dot/launchd.sh "$start"'echo 4 >refusals; said dot_launchd_load com.example /p.plist'
assert_equals "status 0|5|4" "$(head -n 1 <<<"$OUT")|$(grep -c bootstrap <<<"$OUT")|$(grep -c sleep <<<"$OUT")" "the fifth time is enough"
with_lib lib/dot/launchd.sh "$start"'echo 5 >refusals; said dot_launchd_load com.example "/a b.plist"'
assert_equals 'com.example is not running: launchd refused it (5: Input/output error).
It starts at your next login. To start it now: launchctl bootstrap gui/501 "/a b.plist"
status 1' "$(head -n 3 <<<"$OUT")" "five are the end, with what to run"
assert_equals "5|4" "$(tail -n +4 <<<"$OUT" | grep -c bootstrap)|$(grep -c sleep <<<"$OUT")" "and no pause after the last"

test_start "the_library_is_read_once"
with_lib lib/dot/launchd.sh 'dot_launchctl() { echo mine; }; . "$ROOT/lib/dot/launchd.sh"; dot_launchctl'
assert_equals "0|mine" "$RC|$OUT" "so nothing in it is defined again"

print_summary
