#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What the Python checks in tools/ci say about input that the repository does
# not have today: test_checks_on_rare_input.py and test_measures_on_rare_input.py
# call their functions, with no linter, network or GitHub.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "python_checks_name_what_is_wrong_with_rare_input"
if ! python3 -c 'import tomllib' 2>/dev/null; then
  test_skip "python3 tomllib is not installed"
else
  for part in checks measures; do
    RC=0
    OUT="$(python3 "$SCRIPT_DIR/test_${part}_on_rare_input.py" 2>&1)" || RC=$?
    assert_equals "0" "$RC" "every case of the $part passes: $(tail -n 25 <<<"$OUT")"
  done
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
