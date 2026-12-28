#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2154
# Crash injection for lib/dot/generations.sh: chezmoi-apply.sh (recording)
# and rollback.sh are killed with SIGKILL at every command that writes, and
# the home must be the old one, the new one, or the old one after the same
# command runs again. A killed process, not a power cut: nothing here says
# what the disk keeps of writes the kernel had not flushed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

source "$SCRIPT_DIR/../../framework/generations_fixture.sh"

new_home
BEFORE="$(home_is)"
umask 022
run "$APPLY"
AFTER="$(home_is)"

# Each command that writes is replaced by one that counts its calls and, at
# call N, kills the program instead of doing its work. So N = 1, 2, ... stops
# it in every state it goes through, what the shell itself wrote since the
# call before included.
mkdir -p "$WORK/crash"
for tool in cp mv rm ln mkdir rmdir chmod; do
  cat >"$WORK/crash/$tool" <<EOF
#!$REAL_BASH
n=\$((\$(<"$WORK/n") + 1))
echo "\$n" >"$WORK/n"
if [[ "\$n" == "\$CRASH_AT" ]]; then
  kill -9 "\$(<"$WORK/pid")" "\$PPID" 2>/dev/null
  exit 137
fi
PATH="$SYS" exec "$tool" "\$@"
EOF
  chmod +x "$WORK/crash/$tool"
done
cp "$WORK/stubs/chezmoi" "$WORK/crash/chezmoi"
sed -i.orig "s|^  apply)|  apply) PATH='$SYS'|" "$WORK/crash/chezmoi" # the change itself is not the subject

# run_killed N PROGRAM ARG...: run it, killed at write N (0: never). Sets
# WRITES, how many there were.
run_killed() {
  EXTRA=(PATH="$WORK/crash:$SYS" CRASH_AT="$1")
  echo 0 >"$WORK/n"
  shift
  { run "$@"; } 2>/dev/null # the shell's "Killed" notice is not a result
  WRITES="$(<"$WORK/n")"
  EXTRA=()
}

# check I WHAT CONDITION: add I:WHAT to BAD when the condition is false.
BAD=""
check() {
  [[ "$3" == "$4" ]] || BAD+=" $1:$2"
}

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
BAD=""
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
