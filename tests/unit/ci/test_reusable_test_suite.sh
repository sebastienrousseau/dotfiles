#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The two test steps of reusable-test-suite.yml, run with a stand-in for the
# runner: the integration step must not run the unit tests a second time, and
# either fails when a test does.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

if ! runner_tools; then
  test_start "test_suite_steps"
  test_skip "no bash 4 with GNU tools here"
  print_summary
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/test-suite.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
STEP_DIR="$WORK/step"
mkdir -p "$STEP_DIR" "$WORK/run/scripts" "$WORK/run/tests/framework"
cat >"$WORK/run/tests/framework/test_runner.sh" <<'SH'
#!/bin/sh
echo "${RUN_INTEGRATION:-0} $*" >>calls
printf '\033[0;31mTotal failed: %s\033[0m\n' "$(cat failed)"
SH
chmod +x "$WORK/run/tests/framework/test_runner.sh"
mkdir -p "$WORK/run/tools/ci"
cp "$REPO_ROOT/tools/ci/check-test-skips.sh" "$WORK/run/tools/ci/"
cp "$REPO_ROOT/tests/allowed-skips.tsv" "$WORK/run/tests/"
cd "$WORK/run" || exit 1

suite_step() {
  : >calls
  echo "$2" >failed
  workflow_step "$REPO_ROOT/.github/workflows/reusable-test-suite.yml" test-suite "$1"
}

test_start "unit_step_runs_the_whole_suite_once"
suite_step "Unit tests (zero-failure policy)" 0
assert_equals "0|0 --jobs auto" "$RC|$(cat calls)" "and passes when all tests do"
suite_step "Unit tests (zero-failure policy)" 2
assert_equals "1" "$RC" "one that fails stops the job"

test_start "integration_step_runs_the_integration_tests_alone"
suite_step "Integration tests" 0
assert_equals "0|1 --jobs auto --integration-only" "$RC|$(cat calls)" "and passes when all do"
suite_step "Integration tests" 1
assert_equals "1" "$RC" "one that fails stops the job"

print_summary
