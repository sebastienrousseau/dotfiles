#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/check-unrun-lines.py, which compares the lines that no test runs
# with the list of them: test_unrun_lines.py gives it small measurements.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "unrun_lines_and_their_list_agree"
if ! python3 -c 'import tomllib' 2>/dev/null; then
  test_skip "python3 tomllib is not installed"
else
  RC=0
  OUT="$(python3 "$SCRIPT_DIR/test_unrun_lines.py" 2>&1)" || RC=$?
  assert_equals "0" "$RC" "every case passes: $(tail -n 25 <<<"$OUT")"
fi

test_start "the_check_of_unrun_lines_fails_when_nothing_was_measured"
RC=0
OUT="$(python3 "$SCRIPT_DIR/../../../tools/ci/check-unrun-lines.py" 2>&1)" || RC=$?
assert_equals "2|unrun lines: nothing was measured" "$RC|$OUT" "the program itself says so"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
