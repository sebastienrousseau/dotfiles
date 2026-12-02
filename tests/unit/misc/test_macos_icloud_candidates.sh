#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# shellcheck disable=SC1090,SC1091
#
# The iCloud links hook and .chezmoiignore.tmpl name the same macOS home
# folders (WP-I1, F10): the hook links them, the ignore list keeps chezmoi
# from ever managing them. The test compares the two files' lists, read from
# each file, so it is structural by purpose; nothing restates the list.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

TEMPLATE="${TEMPLATE:-$REPO_ROOT/defaults/run_before_macos-icloud-symlinks.sh.tmpl}"
IGNORE="$REPO_ROOT/defaults/.chezmoiignore.tmpl"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/icloud-candidates.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# candidates <template>: the CANDIDATES array, one name per line.
candidates() {
  awk '/^CANDIDATES=\(/ { on = 1; next } on && /^\)/ { exit } on { print $1 }' "$1"
}

# ignored_home_folders: the bare capitalised names in the Darwin block of
# .chezmoiignore.tmpl (the macOS home folders chezmoi must never manage).
ignored_home_folders() {
  awk '/if eq .chezmoi.os "darwin"/,/^{{- end/' "$IGNORE" | grep -E '^[A-Z][A-Za-z]*$'
}

# unignored <template>: candidates the ignore list does not protect.
unignored() {
  local name
  while IFS= read -r name; do
    ignored_home_folders | grep -qx "$name" || echo "$name"
  done < <(candidates "$1")
}

test_start "candidates_are_read_from_the_template"
n="$(candidates "$TEMPLATE" | wc -l | tr -d ' ')"
assert_equals "1" "$([[ "$n" -ge 7 ]] && echo 1 || echo 0)" "at least the seven folders ($n found)"

test_start "every_candidate_is_in_the_chezmoiignore_darwin_block"
assert_equals "" "$(unignored "$TEMPLATE" | tr '\n' ' ')" "no candidate chezmoi could manage"

test_start "an_unignored_candidate_fails_the_check"
awk '{ print } /^CANDIDATES=\(/ { print "  Bogus" }' "$TEMPLATE" >"$WORK/bogus.tmpl"
assert_equals "Bogus" "$(unignored "$WORK/bogus.tmpl" | tr -d '\n')" "a bogus candidate is reported"

test_start "every_ignored_home_folder_is_a_candidate"
# Drop and Safe: decision D5 (manage them again, or document them as manual).
missing=""
while IFS= read -r name; do
  case "$name" in Drop | Safe) continue ;; esac
  candidates "$TEMPLATE" | grep -qx "$name" || missing="$missing $name"
done < <(ignored_home_folders)
assert_equals "" "$missing" "the ignore list names no folder the hook forgot"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
