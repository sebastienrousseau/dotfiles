#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/release/pack-part.sh packs a part of dot, and try-part.sh says whether the
# packed file works in a dot that does not have the part.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/pack-part-test.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
git_in() { git -C "$1" -c user.name=t -c user.email=t@example.org -c commit.gpgsign=false -c core.hooksPath=/dev/null "${@:2}"; }

# A repository of a part as it will be: the part, and its tests.
R="$WORK/repo"
mkdir -p "$R/plugins" "$R/tests/unit/fleet"
cp -R "$REPO_ROOT/plugins/fleet" "$R/plugins/fleet"
version="$(python3 -c 'import sys,tomllib; print(tomllib.load(open(sys.argv[1],"rb"))["version"])' "$R/plugins/fleet/dot-plugin.toml")"
printf 'bash plugins/fleet/dot-fleet --help >/dev/null 2>&1; echo RESULTS:1:1:0\n' >"$R/tests/unit/fleet/test_own.sh"
printf 'exit 1 # plugins/fleet/ plugins/theme\n' >"$R/tests/unit/fleet/test_of_two_parts.sh"
git_in "$R" init -q
git_in "$R" add -A
git_in "$R" commit -q -m x
pack() {
  RC=0
  OUT="$(bash "$REPO_ROOT/tools/release/pack-part.sh" "$@" 2>&1)" || RC=$?
}
try() {
  RC=0
  OUT="$(bash "$REPO_ROOT/tools/release/try-part.sh" "$@" 2>&1)" || RC=$?
}

test_start "only_a_part_is_packed"
pack
assert_equals "2" "$RC" "it asks for a part"
pack ../fleet --from "$R"
assert_equals "2" "$RC" "by its name, not by a path"
pack fleet --form x
assert_equals "2|pack-part.sh: unknown option: --form" "$RC|$OUT" "and for options that exist"
pack theme --from "$R"
assert_contains "no part theme in" "$OUT" "one that is there"
printf 'not an archive' >"$WORK/bad"
try fleet "$WORK/none"
assert_equals "2" "$RC" "only a file can be tried"
try ../fleet "$WORK/bad"
assert_contains "usage: try-part.sh" "$OUT" "under the name of a part"
try fleet "$WORK/bad" --with x
assert_equals "2|try-part.sh: unknown option: --with" "$RC|$OUT" "with options that exist"

# A release is packed on Linux.
if [[ "$(tar --version 2>/dev/null)" == *GNU* ]]; then
  A="$WORK/one/dot-fleet-$version.tar.gz"

  test_start "the_same_files_give_the_same_bytes"
  touch "$R/plugins/fleet/left-by-a-build"
  pack fleet --from "$R" --output "$WORK/one"
  assert_equals "0|$A" "$RC|$OUT" "it says what it made"
  git clone -q "$R" "$WORK/another folder"
  chmod -R g+w "$WORK/another folder/plugins"
  (umask 077 && TZ=Asia/Tokyo bash "$REPO_ROOT/tools/release/pack-part.sh" fleet --from "$WORK/another folder" --output "$WORK/two" >/dev/null)
  assert_equals "" "$(cmp "$A" "$WORK/two/dot-fleet-$version.tar.gz" 2>&1)" "in another folder, at another time"

  test_start "what_is_packed_is_the_part"
  mkdir "$WORK/out"
  tar -xzf "$A" -C "$WORK/out"
  rm "$R/plugins/fleet/left-by-a-build"
  assert_equals "" "$(cd "$WORK" && diff -r repo/plugins/fleet out)" "every file, and none that git does not track"
  assert_equals "yes" "$([[ -x "$WORK/out/dot-fleet" ]] && echo yes)" "a program stays one"

  test_start "a_packed_part_is_tried_in_a_dot_without_it"
  try fleet "$A" --tests "$R" --dot "$REPO_ROOT"
  assert_equals "0" "$RC" "$OUT"
  assert_contains "try-part: fleet: 1 test files, 0 failed" "$OUT" "with its own test, and not one of two parts"
  printf 'echo plugins/fleet/; echo RESULTS:2:1:1\n' >"$R/tests/unit/fleet/test_own.sh"
  try fleet "$A" --tests "$R"
  assert_equals "1" "$RC" "a test that fails fails it"
  assert_contains "FAIL tests/unit/fleet/test_own.sh" "$OUT" "by its name"
  printf 'echo plugins/fleet/; exit 3\n' >"$R/tests/unit/fleet/test_own.sh"
  try fleet "$A" --tests "$R"
  assert_equals "1" "$RC" "so does one that ends without a result"

  test_start "a_test_that_leaves_a_process_does_not_hold_the_trial"
  # shellcheck disable=SC2016 # the text that a test has
  printf 'echo plugins/fleet/; sleep 300 & kill -STOP $!; echo $! >"%s/left"; echo RESULTS:1:1:0\n' "$WORK" >"$R/tests/unit/fleet/test_own.sh"
  SECONDS=0
  try fleet "$A" --tests "$R"
  assert_equals "0|yes" "$RC|$([[ "$SECONDS" -lt 200 ]] && echo yes)" "it goes on at once"
  assert_equals "" "$(ps -o pid= -p "$(cat "$WORK/left")")" "and ends what was left"
  printf 'echo plugins/fleet/; sleep 300\n' >"$R/tests/unit/fleet/test_own.sh"
  TRY_TEST_TIMEOUT=2 try fleet "$A" --tests "$R"
  assert_equals "1" "$RC" "one that does not end fails"
  assert_contains "took longer than 2 seconds" "$OUT" "after a time, with the reason"
  assert_contains "FAIL tests/unit/fleet/test_own.sh" "$OUT" "and its name"
  git_in "$R" rm -q -f tests/unit/fleet/test_own.sh
  try fleet "$A" --tests "$R"
  assert_contains "no test names this part alone" "$OUT" "nothing tried is no success"

  test_start "a_part_that_cannot_be_packed_says_why"
  ln -s /etc/hosts "$R/plugins/fleet/link"
  git_in "$R" add -A
  pack fleet --from "$R" --output "$WORK/three"
  assert_contains "link is not a plain file" "$OUT" "a link"
  assert_equals "1|" "$RC|$(ls "$WORK/three" 2>/dev/null)" "makes no file"
  git_in "$R" rm -q -f plugins/fleet/link
  sed 's/^version = "/version = "./' "$REPO_ROOT/plugins/fleet/dot-plugin.toml" >"$R/plugins/fleet/dot-plugin.toml"
  pack fleet --from "$R" --output "$WORK/three"
  assert_contains "has no version X.Y.Z" "$OUT" "a version with a dot before it"
  : >"$R/plugins/fleet/dot-plugin.toml"
  pack fleet --from "$R"
  assert_contains "has no version X.Y.Z" "$OUT" "no version"
fi

print_summary
