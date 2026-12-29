#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# OpenSSF Scorecard reads the first 30 check suites of a pull request. Each
# workflow starts one, and CodeQL's comes last: in a release, which touches
# every path, 32 to 40 suites hid it, and the SAST check found none.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

# Codecov and code scanning each add one of their own.
APPS=2
LIMIT=30

test_start "a_pull_request_starts_fewer_check_suites_than_scorecard_reads"
started="$(cd "$REPO_ROOT/tests/framework" && python3 -c '
import sys
from pathlib import Path
from config_query import load
starts = {"pull_request", "pull_request_target"}
print(sum(bool(starts & set(load(Path(f))["on"])) for f in sys.argv[1:]))
' "$REPO_ROOT"/.github/workflows/*.yml)"
assert_true "((${started:-0} > 10))" "the workflows were read"
assert_true "((started + APPS < LIMIT))" \
  "$started workflows and $APPS apps: fold a new one into a workflow that is there"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" == 0 ]]
