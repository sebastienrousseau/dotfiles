#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Unit tests for secret governance and provider bridge

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

PROVIDER_FILE="$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox
GOVERNANCE_FILE="$REPO_ROOT/scripts/diagnostics/secret-governance.sh"
HOOK_FILE="$REPO_ROOT/scripts/git-hooks/pre-commit"

test_start "provider_file_exists"
assert_file_exists "$PROVIDER_FILE" "secrets provider bridge should exist"

test_start "governance_file_exists"
assert_file_exists "$GOVERNANCE_FILE" "secret governance script should exist"

test_start "pre_commit_hook_exists"
assert_file_exists "$HOOK_FILE" "pre-commit hook should exist"

test_start "pre_commit_calls_governance"
_sg_tmp="$(mktemp -d "${TMPDIR:-/tmp}/sg-hook.XXXXXX")"
git -C "$_sg_tmp" init -q
_sg_out="$(cd "$_sg_tmp" && bash "$HOOK_FILE" 2>&1 || true)"
rm -rf "$_sg_tmp"
assert_contains "Secret governance" "$_sg_out" "pre-commit hook invokes secret governance"

# Slice 3 (#883): exercise the script under sandbox for line coverage
cov_exercise_script "$PROVIDER_FILE"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
