#!/usr/bin/env bash
# Copyright (c) 2015-2026 Dotfiles. All rights reserved.
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Unit tests for tools/ci/check-changelog.py.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

CHECKER="$REPO_ROOT/tools/ci/check-changelog.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

test_start "repo_changelog_passes"
out="$(python3 "$CHECKER" "$REPO_ROOT/CHANGELOG.md" 2>&1)"
rc=$?
assert_equals 0 "$rc" "repo CHANGELOG.md passes Keep a Changelog check"
assert_contains "OK" "$out" "reports OK"

test_start "rejects_legacy_v_heading"
cat >"$WORK/legacy.md" <<'EOF'
# Changelog

## v0.2.569 (2026-12-12)

### Fixed

- Something.
EOF
rc=0
out="$(python3 "$CHECKER" "$WORK/legacy.md" 2>&1)" || rc=$?
assert_not_equals 0 "$rc" "legacy ## vX.Y.Z heading rejected"
assert_contains "invalid release heading" "$out" "explains invalid heading"

test_start "rejects_missing_reference_link"
cat >"$WORK/nolink.md" <<'EOF'
# Changelog

## [0.2.569] - 2026-12-12

### Fixed

- Something.
EOF
rc=0
out="$(python3 "$CHECKER" "$WORK/nolink.md" 2>&1)" || rc=$?
assert_not_equals 0 "$rc" "missing reference link rejected"
assert_contains "missing comparison/tag reference link" "$out" "explains missing link"

test_start "rejects_nonstandard_latest_section"
cat >"$WORK/badsec.md" <<'EOF'
# Changelog

## [0.2.569] - 2026-12-12

### RandomNotes

- Something.

[0.2.569]: https://github.com/sebastienrousseau/dotfiles/releases/tag/v0.2.569
EOF
rc=0
out="$(python3 "$CHECKER" "$WORK/badsec.md" 2>&1)" || rc=$?
assert_not_equals 0 "$rc" "non-standard section in latest release rejected"
assert_contains "non-standard section" "$out" "explains non-standard section"

test_start "rejects_duplicate_version"
cat >"$WORK/dup.md" <<'EOF'
# Changelog

## [0.2.569] - 2026-12-12

### Fixed

- A.

## [0.2.569] - 2026-12-11

### Fixed

- B.

[0.2.569]: https://github.com/sebastienrousseau/dotfiles/releases/tag/v0.2.569
EOF
rc=0
out="$(python3 "$CHECKER" "$WORK/dup.md" 2>&1)" || rc=$?
assert_not_equals 0 "$rc" "duplicate version rejected"
assert_contains "duplicate release heading" "$out" "explains duplicate heading"

print_summary
