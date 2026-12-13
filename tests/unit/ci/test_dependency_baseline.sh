#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-dependency-baseline.py (P1.26 / AGENTS.md §11).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-dependency-baseline.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dep-baseline.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "repo_lockfiles_pass_committed_baseline"
python3 "$CHECK" --repo "$REPO_ROOT" >/dev/null 2>&1
assert_equals 0 $? "repository lockfiles match supply-chain/dependency-baseline.tsv"

test_start "added_dependency_fails_ratchet"
REPO="$WORK/repo"
mkdir -p "$REPO/supply-chain"
git -C "$REPO" init -q
git -C "$REPO" config user.email "t@e"
git -C "$REPO" config user.name "T"
git -C "$REPO" config commit.gpgsign false
printf 'example.com/a v1.0.0 h1:abc\n' >"$REPO/go.sum"
git -C "$REPO" add go.sum
git -C "$REPO" commit -qm "seed"
python3 "$CHECK" --repo "$REPO" --write-baseline >/dev/null 2>&1
assert_equals 0 $? "writes baseline"
printf 'example.com/b v1.0.0 h1:def\n' >>"$REPO/go.sum"
err="$(python3 "$CHECK" --repo "$REPO" 2>&1)"
rc=$?
assert_equals 1 "$rc" "unrecorded extra dependency fails ratchet"
assert_contains "exceeds baseline 1" "$err" "reports exceeded baseline"

test_summary
