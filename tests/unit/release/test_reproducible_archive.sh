#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The release's own packer (tools/release/pack-dot.sh), run from two copies of
# this repository, under another umask, clock zone and folder, gives the same
# bytes; and tools/ci/compare-release-builds.sh, which CI runs over two whole
# release builds, names what differs when something does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

WORK="$(mktemp -d -t dot-reproducible.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT

compare() {
  RC=0
  OUT="$(bash "$REPO_ROOT/tools/ci/compare-release-builds.sh" "$@" 2>&1)" || RC=$?
}

test_start "usage"
for args in "" "--version" "--version 1.2" "--version 1.2.3 --what"; do
  read -r -a words <<<"$args"
  rc=0
  bash "$REPO_ROOT/tools/release/pack-dot.sh" ${words[@]+"${words[@]}"} >/dev/null 2>&1 || rc=$?
  assert_equals "2" "$rc" "pack-dot.sh '$args' is a usage error"
done
compare "$WORK"
assert_equals "2" "$RC" "one folder is a usage error"
compare "$WORK" "$WORK"
assert_equals "2" "$RC" "a folder is not compared with itself"
mkdir -p "$WORK/empty" "$WORK/other"
compare "$WORK/empty" "$WORK/other"
assert_equals "2" "$RC" "two empty builds are not a pass"

test_start "a_difference_is_named"
for side in a b; do
  mkdir -p "$WORK/$side/dot/bin"
  echo same >"$WORK/$side/SHA256SUMS"
  echo same >"$WORK/$side/dot/README"
  echo "built by $side" >"$WORK/$side/dot/bin/stamp"
  (cd "$WORK/$side" && tar -czf dot.tar.gz dot && rm -r dot)
done
echo extra >"$WORK/b/extra.deb"
echo a >"$WORK/a/notes.txt"
echo b >"$WORK/b/notes.txt"
echo "no package" | tee "$WORK/a/both.deb" >"$WORK/b/both.deb"
echo more >>"$WORK/b/both.deb"
compare "$WORK/a" "$WORK/b"
assert_equals "1|only in one build: extra.deb
differs: both.deb
differs: dot.tar.gz
    Files a/dot/bin/stamp and b/dot/bin/stamp differ
differs: notes.txt" "$RC|$OUT" "the extra file, the archive and its member, and files with nothing inside"
rm "$WORK"/[ab]/notes.txt "$WORK"/[ab]/both.deb

test_start "a_difference_in_the_wrapping_alone_is_one"
rm "$WORK/b/extra.deb"
mkdir "$WORK/open"
tar -xzf "$WORK/a/dot.tar.gz" -C "$WORK/open"
tar -cf - -C "$WORK/open" dot | gzip -1 >"$WORK/b/dot.tar.gz"
touch -t 200001010000 "$WORK/open/dot/README"
tar -cf - -C "$WORK/open" dot | gzip -9 >"$WORK/b/dot.tar.gz"
compare "$WORK/a" "$WORK/b"
assert_equals "1|differs: dot.tar.gz
    same members: the order, dates, modes or compression differ" "$RC|$OUT" "a date is enough"

if ! tar --version 2>/dev/null | grep -q GNU || ! command -v zip >/dev/null 2>&1; then
  echo "SKIP: GNU tar or zip is not installed"
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit "$((TESTS_FAILED > 0))"
fi

# copy_repo DEST: the files git tracks here, as they are in the working tree.
copy_repo() {
  mkdir -p "$1"
  (cd "$REPO_ROOT" && git ls-files -z | while IFS= read -r -d '' file; do
    [[ ! -e "$file" && ! -L "$file" ]] || printf '%s\0' "$file"
  done | tar --null -T - -cf -) | tar -xf - -C "$1"
}

test_start "two_builds_of_one_tree_are_identical"
version="$(config_query "$REPO_ROOT/defaults/.chezmoidata.toml" 'd["dotfiles_version"]')"
copy_repo "$WORK/one/repo"
(umask 077 && copy_repo "$WORK/a much longer path/two")
(cd "$WORK/one/repo" && TZ=UTC bash tools/release/pack-dot.sh --version "$version" --output "$WORK/first") >/dev/null 2>&1
(umask 077 && cd / && TZ=Asia/Tokyo bash "$WORK/a much longer path/two/tools/release/pack-dot.sh" \
  --version "$version" --output "$WORK/second") >/dev/null 2>&1
assert_equals "dot-$version dot-$version.tar.gz dot-$version.zip" "$(LC_ALL=C ls "$WORK/first" | paste -sd' ' -)" "the tree and both archives"
compare "$WORK/first" "$WORK/second"
assert_equals "0" "$RC" "from two folders, umasks and zones: $OUT"
assert_equals "$version" "$(bash "$WORK/second/dot-$version/bin/dot" --version | awk '{ print $NF }')" "and it is the CLI"
assert_equals "$(printf '@echo off\r')" "$(unzip -p "$WORK/first/dot-$version.zip" "dot-$version/bin/dot.cmd" | head -n 1)" "with the launcher for cmd.exe"

test_start "a_build_that_records_its_folder_fails"
echo 'pwd >"$dest/share/built-in"' >>"$WORK/a much longer path/two/tools/release/stage-dot.sh"
(cd / && bash "$WORK/a much longer path/two/tools/release/pack-dot.sh" --version "$version" --output "$WORK/third") >/dev/null 2>&1
compare "$WORK/first" "$WORK/third"
assert_equals "1" "$RC" "the comparison fails"
assert_contains "differs: dot-$version.zip" "$OUT" "and names the archive"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
