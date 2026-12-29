#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2154
# rollback.sh killed at every command that writes: the home must be the old
# one, by itself or after the same command runs again.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"
source "$SCRIPT_DIR/../../framework/generations_crash_fixture.sh"

# rollback_killed_at I: the rollback killed at write I, then run again.
RESUMED=0
rollback_killed_at() {
  local now
  rm -rf "${H:?}"
  cp -Rp "$WORK/after" "$H"
  run_killed "$1" "$ROLLBACK" --force
  now="$(home_is)"
  if [[ -e "$B/.rollback" ]]; then
    RESUMED=$((RESUMED + 1))
  elif [[ "$now" != "$BEFORE" ]]; then
    check "$1" changed-without-a-journal "$now" "$AFTER"
  fi
  if [[ "$now" != "$BEFORE" || -e "$B/.rollback" ]]; then
    run "$ROLLBACK" --force
    check "$1" exit-status "$RC" 0
  fi
  check "$1" not-restored "$(home_is)" "$BEFORE"
  check "$1" left-behind "$(find "$H" -name '.dot-rollback.*' -o -name .rollback)" ""
}

test_start "a_rollback_killed_at_every_write_is_finished_by_running_it_again"
new_home
run "$APPLY"
cp -Rp "$H" "$WORK/after" # the home after the apply, its generation included
run_killed 0 "$ROLLBACK" --force
total="$WRITES"
assert_equals "0 $BEFORE" "$RC $(home_is)" "not killed, it takes $total writes and restores the home"
for ((i = 1; i <= total; i++)); do rollback_killed_at "$i"; done
assert_equals "" "$BAD" "every kill ends in the old home, by itself or after one more run"
assert_true "((RESUMED > 10))" "$RESUMED of those kills were half way through"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
