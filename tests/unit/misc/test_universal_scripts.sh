#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BIN_DIR="$REPO_ROOT/defaults/dot_local/bin"

test_start "bin_dir_exists"
assert_dir_exists "$BIN_DIR" "bin directory should exist"

# Test cb
test_start "cb_script_exists"
assert_file_exists "$BIN_DIR/executable_cb" "cb script should exist"

# Test open
test_start "open_script_exists"
assert_file_exists "$BIN_DIR/executable_open" "open script should exist"

# Test notify
test_start "notify_script_exists"
assert_file_exists "$BIN_DIR/executable_notify" "notify script should exist"

# Test extract
test_start "extract_script_exists"
assert_file_exists "$BIN_DIR/executable_extract" "extract script should exist"

# Test up
test_start "up_script_exists"
assert_file_exists "$BIN_DIR/executable_up" "up script should exist"

# Test bm
test_start "bm_script_exists"
assert_file_exists "$BIN_DIR/executable_bm" "bm script should exist"

# Test win
test_start "win_script_exists"
assert_file_exists "$BIN_DIR/executable_win" "win script should exist"

# Test als configuration
test_start "als_fish_exists"
assert_file_exists "$REPO_ROOT/defaults/dot_config/fish/functions/als.fish" "als.fish should exist"

test_start "als_data_tmpl_exists"
assert_file_exists "$REPO_ROOT/defaults/dot_config/shell/als_data.txt.tmpl" "als_data.txt.tmpl should exist"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
