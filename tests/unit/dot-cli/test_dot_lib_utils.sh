#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Unit tests for dot/lib/utils.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/mocks.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

UTILS_FILE="$REPO_ROOT/lib/dot/utils.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

# Test: utils.sh file exists
test_start "utils_file_exists"
assert_file_exists "$UTILS_FILE" "utils.sh should exist"

# Test: the helpers behave as documented
test_start "utils_defines_functions"
library_status() { bash -c 'source "$1"; shift; "$@"' _ "$UTILS_FILE" "$@" >/dev/null 2>&1 && echo 0 || echo $?; }
assert_equals "0" "$(library_status has_command bash)" "has_command finds bash"
assert_equals "1" "$(library_status has_command dot-no-such-command)" "and not a missing command"
assert_equals "0" "$(library_status validate_name ok-name.1)" "validate_name accepts a safe name"
assert_equals "1" "$(library_status validate_name '../x')" "and rejects a path"
assert_equals "1" "$(library_status validate_name ..)" "and the parent directory"
assert_equals "3" "$(library_status die boom 3)" "die exits with the code it is given"
assert_contains "boom" "$(bash -c 'source "$1"; die boom' _ "$UTILS_FILE" 2>&1 >/dev/null)" "die prints to stderr"

# Test: shellcheck compliance
echo ""
echo "Utils library tests completed."

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
