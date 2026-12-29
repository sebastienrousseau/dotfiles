#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# scripts/ops/release.sh's steps, run by sourcing the script: one release at
# a time (the lock lives in XDG_RUNTIME_DIR when that is a writable
# directory), and the push happens only on an explicit yes.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

RELEASE="$REPO_ROOT/scripts/ops/release.sh"
WORK="$(mktemp -d -t dot-release-steps.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/xdg" "$WORK/tmp" "$WORK/free" "$WORK/held"
printf '#!/bin/sh\nexit 0\n' >"$WORK/free/flock"
printf '#!/bin/sh\nexit 1\n' >"$WORK/held/flock"
chmod +x "$WORK/free/flock" "$WORK/held/flock"

# lock <flock dir> <XDG_RUNTIME_DIR>: acquire the lock, then print where it is.
lock() {
  PATH="$1:$PATH" XDG_RUNTIME_DIR="$2" TMPDIR="$WORK/tmp" bash -c \
    'source "$1" >/dev/null 2>&1 && acquire_release_lock 2>&1 && echo "got $LOCK_FILE"' _ "$RELEASE"
}

test_start "lock_is_taken_in_a_writable_xdg_runtime_dir"
out="$(lock "$WORK/free" "$WORK/xdg")"
assert_equals "got $WORK/xdg/dotfiles-release.lock" "$out" "the lock file is under XDG_RUNTIME_DIR"

test_start "lock_falls_back_to_tmpdir"
out="$(lock "$WORK/free" "$WORK/missing")"
assert_equals "got $WORK/tmp/dotfiles-release.lock" "$out" "no XDG_RUNTIME_DIR directory: TMPDIR"

test_start "a_held_lock_stops_a_second_release"
rc=0
out="$(lock "$WORK/held" "$WORK/xdg")" || rc=$?
assert_equals "75" "$rc" "exits 75, so that no script takes it for done"
assert_contains "Another release is in progress" "$out" "says why"
assert_false "[[ \"$out\" == *'got '* ]]" "and goes no further"

# push <answer>: run push_release with git stubbed; a real call prints STUB-GIT.
push() {
  printf '%s\n' "$1" | bash -c '
    source "$1" >/dev/null 2>&1
    git() { echo "STUB-GIT $*"; }
    push_release 1.2.3 main 2>&1' _ "$RELEASE"
}

test_start "push_only_on_yes"
assert_contains "STUB-GIT push origin main --follow-tags" "$(push y)" "y pushes"
assert_contains "STUB-GIT push origin main --follow-tags" "$(push Y)" "Y pushes"
for answer in "" n ny yes; do
  out="$(push "$answer")"
  assert_false "[[ \"\$out\" == *STUB-GIT* ]]" "'$answer' does not push"
  assert_contains "Skipped push" "$out" "'$answer' says how to push by hand"
done

test_start "executing_runs_main_sourcing_does_not"
out="$(bash "$RELEASE" --bogus 2>&1)" || true
assert_contains "Unknown argument: --bogus" "$out" "executed: main parses the arguments"
out="$(bash -c 'source "$1" --bogus 2>&1; echo sourced' _ "$RELEASE")"
assert_equals "sourced" "$(tail -1 <<<"$out")" "sourced: main does not run"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
