#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# What config.sh says to no command and to one it does not know. Its commands
# are run by test_dot_core_module_paths.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

CORE_FILE="$REPO_ROOT/plugins/config/libexec/config.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

# No command is refused, and an unknown command is named (config.sh, which
# took the core commands, P2.1, has no usage text of its own: the entry
# and `dot help config` are the user's way in).
test_start "core_without_a_command_prints_usage_and_fails"
core_out="$(bash "$CORE_FILE" 2>&1)"
assert_equals "1" "$?" "no command exits 1"
assert_contains "Unknown config command" "$core_out" "and says so"
test_start "core_rejects_an_unknown_command"
core_out="$(bash "$CORE_FILE" frobnicate 2>&1)"
assert_equals "1" "$?" "an unknown command exits 1"
assert_contains "Unknown config command: frobnicate" "$core_out" "and is named"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
