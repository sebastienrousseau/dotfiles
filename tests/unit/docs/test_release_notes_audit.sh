#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The post-publish release-notes audit (WP-L4.6, F29): v0.2.562 and
# v0.2.563 shipped without their Checksums section. Runs the real check on
# fixtures in the published shape, and its --fix on copies of them.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-release-notes.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

A1="$(printf 'a%.0s' {1..64})"
B2="$(printf 'b%.0s' {1..64})"
TAIL='**Full Changelog**: https://github.com/sebastienrousseau/dotfiles/compare/v0.2.565...v0.2.566'

# release <file> <title> <body>: a release JSON with two assets.
release() {
  python3 - "$1" "$2" "$3" "$A1" "$B2" <<'PY'
import json, sys
path, name, body, a, b = sys.argv[1:]
assets = [{"name": "dot-0.2.566.tar.gz", "digest": "sha256:" + a},
          {"name": "SHA256SUMS", "digest": "sha256:" + b}]
json.dump({"name": name, "body": body, "assets": assets}, open(path, "w"), ensure_ascii=False)
PY
}

# run <file> [--fix]: the check's exit code; its output in $WORK/out.
run() {
  local rc=0
  python3 "$CHECK" v0.2.566 --json-file "$@" >"$WORK/out" 2>&1 || rc=$?
  echo "$rc"
}

GOOD="## Highlights ⭐️

* Something.

## What's Changed
* chore(release): v0.2.566 by @sebastienrousseau

## Checksums

SHA-256 of every asset attached to this release:

\`\`\`text
$B2  SHA256SUMS
$A1  dot-0.2.566.tar.gz
\`\`\`

$TAIL"

NO_SUMS="## Highlights ⭐️

* Something.

## What's Changed
* chore(release): v0.2.566 by @sebastienrousseau

$TAIL"

test_start "well_formed_notes_pass"
release "$WORK/good.json" "dotfiles 0.2.566" "$GOOD"
assert_equals "0" "$(run "$WORK/good.json")" "the published shape passes"

test_start "missing_checksums_fails"
release "$WORK/nosums.json" "dotfiles 0.2.566" "$NO_SUMS"
assert_equals "1" "$(run "$WORK/nosums.json")" "no Checksums section is an error"
assert_contains "no '## Checksums' section" "$(cat "$WORK/out")" "the missing section is named"

test_start "wrong_digest_fails"
release "$WORK/stale.json" "dotfiles 0.2.566" "${GOOD/$A1  dot/$B2  dot}"
assert_equals "1" "$(run "$WORK/stale.json")" "a stale SHA-256 is an error"
assert_contains "wrong SHA-256 for dot-0.2.566.tar.gz" "$(cat "$WORK/out")" "the asset is named"

test_start "wrong_title_fails"
release "$WORK/title.json" "v0.2.566" "$GOOD"
assert_equals "1" "$(run "$WORK/title.json")" "a title other than 'dotfiles <version>' is an error"

test_start "em_dash_fails"
release "$WORK/dash.json" "dotfiles 0.2.566" "${GOOD/Something./Something — else.}"
assert_equals "1" "$(run "$WORK/dash.json")" "an em dash is an error"

test_start "changelog_not_last_fails"
release "$WORK/tail.json" "dotfiles 0.2.566" "${GOOD/$TAIL/}
$TAIL

## Checksums"
assert_equals "1" "$(run "$WORK/tail.json")" "the Full Changelog line must be last"

test_start "fix_adds_missing_checksums"
release "$WORK/fix.json" "dotfiles 0.2.566" "$NO_SUMS"
assert_equals "0" "$(run "$WORK/fix.json" --fix)" "--fix leaves a passing release"
assert_equals "0" "$(run "$WORK/fix.json")" "the stored notes pass on their own"
assert_contains "$A1  dot-0.2.566.tar.gz" "$(cat "$WORK/fix.json")" "the digest is listed"

test_start "fix_is_idempotent_on_good_notes"
release "$WORK/same.json" "dotfiles 0.2.566" "$GOOD"
cp "$WORK/same.json" "$WORK/before.json"
run "$WORK/same.json" --fix >/dev/null
assert_equals "$(cat "$WORK/before.json")" "$(cat "$WORK/same.json")" "--fix does not touch notes that pass"

test_start "fix_does_not_hide_a_wrong_title"
release "$WORK/both.json" "v0.2.566" "$NO_SUMS"
assert_equals "1" "$(run "$WORK/both.json" --fix)" "--fix corrects Checksums only; the title still fails"

test_start "fix_title_corrects_prefixed_release_title"
release "$WORK/fixtitle.json" "v0.2.566" "$GOOD"
assert_equals "0" "$(run "$WORK/fixtitle.json" --fix --fix-title)" "--fix --fix-title repairs the title"
assert_contains '"name": "dotfiles 0.2.566"' "$(cat "$WORK/fixtitle.json")" "stored title is dotfiles 0.2.566"

test_summary
