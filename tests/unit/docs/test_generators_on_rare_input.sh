#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What the generators in tools/docs, the theme programs and a few more of our
# Python programs say about input that the repository does not have today:
# test_generators_on_rare_input.py calls their functions.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "python_generators_name_what_is_wrong_with_rare_input"
if ! python3 -c 'import tomllib' 2>/dev/null; then
  test_skip "python3 tomllib is not installed"
else
  RC=0
  OUT="$(python3 "$SCRIPT_DIR/test_generators_on_rare_input.py" 2>&1)" || RC=$?
  assert_equals "0" "$RC" "every case passes: $(tail -n 25 <<<"$OUT")"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
