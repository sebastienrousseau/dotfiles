#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016,SC2034,SC2154
# Crash injection for lib/dot/generations.sh, shared by
# test_generations_crash.sh and test_generations_crash_rollback.sh (two files,
# so that they run side by side): a program is killed with SIGKILL at every
# command that writes. A killed process, not a power cut: nothing here says
# what the disk keeps of writes the kernel had not flushed.
source "$(dirname "${BASH_SOURCE[0]}")/generations_fixture.sh"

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
