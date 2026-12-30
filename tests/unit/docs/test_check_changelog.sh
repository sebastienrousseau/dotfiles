#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# test-kind: structural
# Unit tests for tools/ci/check-changelog.py and release.sh changelog insertion.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/trace_env.sh"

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

test_start "release_sh_update_changelog_handles_existing_and_missing"
REL_FUNCS="$WORK/rel_funcs.sh"
trace_functions "$REPO_ROOT/scripts/ops/release.sh" "$REL_FUNCS" insert_before _update_changelog
cat >"$WORK/rel.md" <<'EOF'
# Changelog

## [0.2.569] - 2026-12-12

### Fixed

- Old.

[0.2.569]: https://github.com/sebastienrousseau/dotfiles/releases/tag/v0.2.569
EOF
bash -c "
  log_success() { :; }
  log_warn() { printf 'WARN:%s\n' \"\$*\"; }
  source '$REL_FUNCS'
  _update_changelog '$WORK/rel.md' '0.2.569' '0.2.570' '2026-12-13'
"
assert_equals 0 $? "_update_changelog succeeds on existing file"
assert_file_contains "$WORK/rel.md" "## [0.2.570] - 2026-12-13" "inserts Keep a Changelog heading"
assert_file_contains "$WORK/rel.md" "[0.2.570]: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.569...v0.2.570" "inserts comparison link"

out="$(
  bash -c "
    log_success() { :; }
    log_warn() { printf 'WARN:%s\n' \"\$*\"; }
    source '$REL_FUNCS'
    _update_changelog '$WORK/nonexistent.md' '0.2.569' '0.2.570' '2026-12-13'
  " 2>&1
)"
assert_equals 0 $? "_update_changelog returns 0 when changelog missing"
assert_contains "WARN:CHANGELOG.md not found" "$out" "warns when changelog missing"

print_summary
