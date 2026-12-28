#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/check-claims.py: true claims pass, and each kind of false one is
# refused (test_check_claims.py); and this repository's own claims hold.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! python3 -c 'import tomllib' >/dev/null 2>&1; then
  echo "SKIP: python3 with tomllib (3.11+) not available"
  echo "RESULTS:0:0:0"
  exit 0
fi

test_start "claims_checker_cases"
out="$(python3 "$SCRIPT_DIR/test_check_claims.py" 2>&1)"
assert_equals "0" "$?" "every case: $(tail -n 3 <<<"$out")"

test_start "this_repository_claims_hold"
out="$(python3 "$REPO_ROOT/tools/ci/check-claims.py" 2>&1)"
assert_equals "0" "$?" "every claim has its evidence: $out"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
