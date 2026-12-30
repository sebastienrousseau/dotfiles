#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for lib/dot/installer-digest.sh.
# Achieves full branch coverage of dot_installer_source, _dot_sha256,
# dot_installer_digest, and dot_installer_digest_known.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/installer-digest.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

source "$REPO_ROOT/lib/dot/installer-digest.sh"

test_start "installer_digest_resource_guard_is_idempotent"
source "$REPO_ROOT/lib/dot/installer-digest.sh"
assert_equals 0 $? "re-sourcing returns 0"

test_start "installer_source_non_repo_is_tree"
mkdir -p "$WORK/plain"
assert_equals "tree" "$(dot_installer_source "$WORK/plain" "1.0.0")" "non-git dir returns tree"

test_start "installer_digest_reads_working_tree_and_handles_missing_installer"
assert_equals "" "$(dot_installer_digest "$WORK/plain" "1.0.0")" "missing install.sh yields empty digest"
printf '#!/bin/sh\necho v1\n' >"$WORK/plain/install.sh"
expected="$(_dot_sha256 <"$WORK/plain/install.sh")"
assert_true "[[ ${#expected} -eq 64 ]]" "sha256 digest is 64 hex chars"
assert_equals "$expected" "$(dot_installer_digest "$WORK/plain" "1.0.0")" "matches working tree install.sh"

test_start "installer_digest_works_with_either_tool"
mkdir -p "$WORK/one" "$WORK/none"
ln -s "$(type -P awk)" "$WORK/one/awk"
if [[ -n "$(type -P sha256sum)" ]]; then
  ln -s "$(type -P sha256sum)" "$WORK/one/sha256sum"
else
  printf '#!/bin/sh\nexec %s -a 256\n' "$(type -P shasum)" >"$WORK/one/sha256sum"
  chmod +x "${WORK:?}/one/sha256sum"
fi
assert_equals "$expected" "$(PATH="$WORK/one" _dot_sha256 <"$WORK/plain/install.sh")" "sha256sum alone gives the same digest"
assert_equals "" "$(PATH="$WORK/none" _dot_sha256 <"$WORK/plain/install.sh")" "neither gives nothing"

test_start "installer_source_and_digest_prefer_tag_over_dirty_tree"
REPO="$WORK/repo"
mkdir -p "$REPO"
git -C "$REPO" init -q
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "Test User"
git -C "$REPO" config commit.gpgsign false
git -C "$REPO" config tag.gpgsign false
printf '#!/bin/sh\necho tagged\n' >"$REPO/install.sh"
git -C "$REPO" add install.sh
git -C "$REPO" commit -qm "init"
git -C "$REPO" tag v1.2.3
tag_digest="$(_dot_sha256 <"$REPO/install.sh")"
printf '#!/bin/sh\necho modified\n' >"$REPO/install.sh"
assert_equals "tag" "$(dot_installer_source "$REPO" "1.2.3")" "tagged repo returns tag"
assert_equals "$tag_digest" "$(dot_installer_digest "$REPO" "1.2.3")" "reads install.sh from tag"
assert_equals "tree" "$(dot_installer_source "$REPO" "9.9.9")" "untagged version in full clone returns tree"
assert_true "dot_installer_digest_known '$REPO' '1.2.3'" "tagged version digest is known"

test_start "installer_source_and_known_detect_shallow_clone_without_tag"
SHALLOW="$WORK/shallow"
git clone -q --depth 1 --no-tags "file://$REPO" "$SHALLOW"
assert_equals "unknown" "$(dot_installer_source "$SHALLOW" "1.2.3")" "shallow clone without tag returns unknown"
err="$(dot_installer_digest_known "$SHALLOW" "1.2.3" 2>&1)"
rc=$?
assert_equals 1 "$rc" "digest_known fails for shallow clone without tag"
assert_contains "shallow clone" "$err" "error mentions shallow clone"
assert_contains "git fetch --unshallow --tags" "$err" "error tells user how to recover"

test_start "dot_sha256_works_with_shasum_or_sha256sum"
out="$(printf 'hello' | _dot_sha256)"
assert_equals "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824" "$out" "known SHA-256 of hello"

test_summary
