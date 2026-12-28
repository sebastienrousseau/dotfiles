#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2154
# chezmoi-apply.sh (recording) killed at every command that writes: the home
# must be the old one, or the new one with the generation that undoes it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"
source "$SCRIPT_DIR/../../framework/generations_crash_fixture.sh"

# apply_killed_at I: the apply killed at write I, then what a user does next.
OLD=0
apply_killed_at() {
  new_home
  run_killed "$1" "$APPLY"
  if [[ -e "$WORK/applied" ]]; then
    check "$1" new-home "$(home_is) $(count _pre_apply)" "$AFTER 1"
  else
    OLD=$((OLD + 1))
    check "$1" old-home "$(home_is)" "$BEFORE"
  fi
  # Whatever was left, the next apply works, clears it and can be undone.
  run "$APPLY"
  check "$1" next-apply "$RC $(home_is)" "0 $AFTER"
  check "$1" partial-left "$(find "$B" -maxdepth 1 -name '.partial.*')" ""
  run "$ROLLBACK" --force
  # Killed after the apply, the next one saved the home it left.
  [[ "$(home_is)" == "$BEFORE" ]] || run "$ROLLBACK" --force
  check "$1" rollback "$(home_is)" "$BEFORE"
}

test_start "recording_killed_at_every_write_leaves_the_old_home_and_a_way_on"
new_home
run_killed 0 "$APPLY"
total="$WRITES"
assert_equals "0" "$RC" "not killed, it takes $total writes"
for ((i = 1; i <= total; i++)); do apply_killed_at "$i"; done
assert_equals "" "$BAD" "every kill leaves the old home, or the new one with its generation"
assert_true "((OLD > 10))" "$OLD of those kills came before the apply"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
