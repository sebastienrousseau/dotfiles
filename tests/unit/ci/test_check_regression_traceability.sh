#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Tests for tools/ci/check-regression-traceability.sh — enforces
# Regression-for / Closes traceability headers on new test files.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

SCRIPT_FILE="$REPO_ROOT/tools/ci/check-regression-traceability.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "script_exists"
assert_file_exists "$SCRIPT_FILE" "tools/ci/check-regression-traceability.sh must exist"

test_start "passes_on_repo_regression_suites"
bash "$SCRIPT_FILE" >/dev/null 2>&1
assert_equals 0 $? "check-regression-traceability.sh passes on repository"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
