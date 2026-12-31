#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# WP-B3.4 (F21): an extra or missing installed file used to pass the install
# smoke. tools/ci/check-install-tree.sh compares what `make install` placed
# with tests/fixtures/install-tree.txt: every path outside the program tree,
# and the program tree's top-level entries. This stages a release archive,
# installs it with its own Makefile into an empty DESTDIR, and checks the
# tree, then shows a missing, an extra and an unlisted path each fail.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-install-tree.sh"
FIXTURE="$REPO_ROOT/tests/fixtures/install-tree.txt"
WORK="$(mktemp -d -t dot-install-tree.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if ! command -v python3 >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; then
  echo "SKIP: python3 or make is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

bash "$REPO_ROOT/tools/release/stage-dot.sh" "$WORK/dot" >/dev/null 2>&1
make -s -C "$WORK/dot" install PREFIX=/usr DESTDIR="$WORK/root" >/dev/null 2>&1
ROOT="$WORK/root/usr"

check() { bash "$CHECK" "$@" >"$WORK/out" 2>&1; }

test_start "an_installed_release_matches_the_fixture"
rc=0
check "$ROOT" "$FIXTURE" || rc=$?
assert_equals "0" "$rc" "make install placed exactly the fixture's tree: $(cat "$WORK/out")"

test_start "a_path_missing_from_the_install_fails"
grep -v '^share/man/man1/dot-system\.1dot$' "$FIXTURE" >"$WORK/short.txt"
cp "$FIXTURE" "$WORK/full.txt"
rm "$ROOT/share/man/man1/dot-system.1dot"
rc=0
check "$ROOT" "$WORK/full.txt" || rc=$?
assert_equals "1" "$rc" "a page the fixture lists is gone"
assert_contains "missing: share/man/man1/dot-system.1dot" "$(cat "$WORK/out")" "and is named"

test_start "an_extra_installed_path_fails"
: >"$ROOT/share/man/man1/dot-system.1dot"
: >"$ROOT/share/doc/dotfiles/stray.txt"
rc=0
check "$ROOT" "$FIXTURE" || rc=$?
assert_equals "1" "$rc" "a file nobody listed"
assert_contains "extra: share/doc/dotfiles/stray.txt" "$(cat "$WORK/out")" "is named"
rm "$ROOT/share/doc/dotfiles/stray.txt"

test_start "a_fixture_line_with_no_installed_path_fails"
rc=0
check "$ROOT" "$WORK/short.txt" || rc=$?
assert_equals "1" "$rc" "dropping a line from the fixture fails the check"
assert_contains "extra: share/man/man1/dot-system.1dot" "$(cat "$WORK/out")" "the installed page is now unlisted"

test_start "a_missing_program_directory_fails"
mv "$ROOT/lib/dotfiles/scripts" "$WORK/scripts.moved"
rc=0
check "$ROOT" "$FIXTURE" || rc=$?
assert_equals "1" "$rc" "the program tree lost scripts/"
assert_contains "missing: lib/dotfiles/scripts/" "$(cat "$WORK/out")" "is named"
mv "$WORK/scripts.moved" "$ROOT/lib/dotfiles/scripts"

test_start "usage_errors"
rc=0
check || rc=$?
assert_equals "2" "$rc" "no prefix"
rc=0
check "$WORK/nowhere" "$FIXTURE" || rc=$?
assert_equals "2" "$rc" "a prefix that does not exist"

test_start "install_smoke_passes_on_a_release_archive"
# The archive as release-package-dot.yml builds it: dot-<version>/ in a tarball.
DOT_CLI="$REPO_ROOT/bin/dot"
version="$(bash "$DOT_CLI" --version)"
version="${version#dot }"
bash "$REPO_ROOT/tools/release/stage-dot.sh" "$WORK/pkg/dot-$version" >/dev/null 2>&1
tar -czf "$WORK/dot-$version.tar.gz" -C "$WORK/pkg" "dot-$version"
SMOKE="$REPO_ROOT/tools/ci/install-smoke.sh"
rc=0
bash "$SMOKE" "$WORK/dot-$version.tar.gz" "$version" >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "install, run, uninstall: $(tail -3 "$WORK/out")"
assert_contains "install tree matches" "$(cat "$WORK/out")" "the tree was checked"

test_start "install_smoke_fails_when_the_tree_differs"
rc=0
bash "$SMOKE" "$WORK/dot-$version.tar.gz" "$version" "$WORK/short.txt" >"$WORK/out" 2>&1 || rc=$?
assert_not_equals "0" "$rc" "a fixture one page short fails the smoke"
rc=0
bash "$SMOKE" "$WORK/missing.tar.gz" "$version" >/dev/null 2>&1 || rc=$?
assert_equals "2" "$rc" "no archive: usage error"

test_start "a_file_uninstall_leaves_behind_fails_the_smoke"
# WP-B3.5 (F22): an archive whose uninstall rule forgets the fish completion.
mkdir -p "$WORK/leaky"
cp -R "$WORK/pkg/dot-$version" "$WORK/leaky/dot-$version"
cat >"$WORK/leak.sed" <<'SED'
/^[[:space:]]*rm -f .*FISHCOMPDIR/ s| "$(DESTDIR)$(FISHCOMPDIR)/$(COMMAND).fish"||
SED
sed -f "$WORK/leak.sed" "$WORK/pkg/dot-$version/Makefile" >"$WORK/leaky/dot-$version/Makefile"
tar -czf "$WORK/leaky.tar.gz" -C "$WORK/leaky" "dot-$version"
rc=0
bash "$SMOKE" "$WORK/leaky.tar.gz" "$version" >"$WORK/out" 2>&1 || rc=$?
assert_equals "1" "$rc" "uninstall leaving a file fails the smoke"
assert_contains "left after uninstall: share/fish/vendor_completions.d/dot.fish" "$(cat "$WORK/out")" "and names it"

test_start "the_fixture_lists_one_page_per_domain"
want="$( (
  echo dot.1
  awk -F'|' '$1 == "dom" {print "dot-" $2 ".1dot"}' "$REPO_ROOT/lib/dot/data/commands.txt"
) | LC_ALL=C sort)"
got="$(sed -n 's|^share/man/man1/||p' "$FIXTURE" | LC_ALL=C sort)"
assert_equals "$want" "$got" "share/man/man1 in the fixture follows the command table's domains"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
