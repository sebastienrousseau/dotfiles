#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# A line ending in a version-sync:keep comment is history: a bump leaves it
# alone and the consistency check does not count it (WP-V1, F58). The file's
# other lines still move. Sources scripts/version-sync.sh (main does not run
# when sourced) and runs its real update and verify steps on a fixture.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/docs"
fixture() {
  cat >"$WORK/docs/guide.md" <<'MD'
Install **Version**: v0.2.100 of the dotfiles.
The layout changed in v0.2.050 (see the migration). <!-- version-sync:keep -->
# Fixed in v0.2.050 upstream # version-sync:keep
Download from /releases/tag/v0.2.100 today.
tar -xzf dot-0.2.100.tar.gz
mise use 'github:sebastienrousseau/dotfiles[asset_pattern=dot-*.tar.gz]@0.2.100' 'github:other/tool[a=b]@0.2.050'
MD
}
# verify <version>: version-sync's consistency check on the fixture.
verify() {
  (
    source "$REPO_ROOT/scripts/version-sync.sh"
    cd "$WORK" || exit 1
    verify_version_consistency "$1" docs/guide.md
  ) >/dev/null 2>&1
}

fixture

(
  source "$REPO_ROOT/scripts/version-sync.sh"
  cd "$WORK" || exit 1
  _vs_update_one docs/guide.md 9.9.9 false
) 2>/dev/null
OUT="$(cat "$WORK/docs/guide.md")"

test_start "keep_marker_leaves_the_marked_lines_alone"
assert_contains "The layout changed in v0.2.050 (see the migration). <!-- version-sync:keep -->" "$OUT" "the HTML-comment marker keeps its line"
assert_contains "# Fixed in v0.2.050 upstream # version-sync:keep" "$OUT" "the shell-comment marker keeps its line"

test_start "keep_marker_still_moves_the_unmarked_lines"
assert_contains "Install **Version**: v9.9.9 of the dotfiles." "$OUT" "the surface line follows the release"
assert_contains "/releases/tag/v9.9.9 today" "$OUT" "the link follows the release"
assert_contains "tar -xzf dot-9.9.9.tar.gz" "$OUT" "the release archive name follows the release"
assert_contains "dotfiles[asset_pattern=dot-*.tar.gz]@9.9.9' 'github:other/tool[a=b]@0.2.050'" "$OUT" "the mise pin follows it, another tool's does not"
assert_equals "6" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" "no line added or lost"

test_start "keep_marker_lines_do_not_count_as_drift"
fixture
rc=0
verify 0.2.100 || rc=$?
assert_equals "0" "$rc" "the marked v0.2.050 lines are not inconsistencies"

test_start "stale_archive_name_is_drift"
fixture
sed -i.bak 's/dot-0.2.100/dot-0.2.099/' "$WORK/docs/guide.md"
rc=0
verify 0.2.100 || rc=$?
assert_equals "1" "$rc" "an archive name from another release is reported"

test_start "stale_mise_pin_is_drift"
fixture
sed -i.bak 's/gz]@0.2.100/gz]@0.2.099/' "$WORK/docs/guide.md"
rc=0
verify 0.2.100 || rc=$?
assert_equals "1" "$rc" "a pin from another release is reported"

test_start "keep_marker_removed_is_drift_again"
fixture
sed -i.bak 's/ # version-sync:keep$//' "$WORK/docs/guide.md"
rc=0
verify 0.2.100 || rc=$?
assert_equals "1" "$rc" "without the marker the old version is reported"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
