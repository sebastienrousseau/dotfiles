#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# No workflow discards the test suite's exit code (WP-Q6.11, F7): a
# `test_runner.sh ... || true` leg stays green whatever fails. Runs the real
# check on the repository's workflows and on fixture workflows.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-suite-exit-codes.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# workflow <name> <run line>: a fixture workflow whose one step runs <run line>.
workflow() {
  mkdir -p "$WORK/wf"
  cat >"$WORK/wf/$1.yml" <<YML
jobs:
  test:
    steps:
      - run: |
          $2
YML
}

# run <dir>: the check on <dir>; its exit code in $RC, its output in $OUT.
run() {
  RC=0
  OUT="$(python3 "$CHECK" "$1" 2>&1)" || RC=$?
}

test_start "the_repository_workflows_pass"
run "$REPO_ROOT/.github/workflows"
assert_equals "0" "$RC" "no workflow discards the suite's exit code"

test_start "or_true_fails"
rm -rf "$WORK/wf"
workflow bad './tests/framework/test_runner.sh || true'
run "$WORK/wf"
assert_equals "1" "$RC" "|| true after the suite is refused"

test_start "the_failure_names_the_file_and_line"
assert_contains "bad.yml:5" "$OUT" "file and line"

test_start "or_colon_fails"
rm -rf "$WORK/wf"
workflow bad './tests/framework/test_runner.sh --jobs auto >log 2>&1 || :'
run "$WORK/wf"
assert_equals "1" "$RC" "|| : is the same discard"

test_start "a_continued_line_fails"
rm -rf "$WORK/wf"
mkdir -p "$WORK/wf"
cat >"$WORK/wf/bad.yml" <<'YML'
jobs:
  test:
    steps:
      - run: |
          ./tests/framework/test_runner.sh --jobs auto \
            >log 2>&1 || true
YML
run "$WORK/wf"
assert_equals "1" "$RC" "a discard on the continuation line counts"

test_start "a_recorded_exit_code_passes"
rm -rf "$WORK/wf"
workflow good './tests/framework/test_runner.sh >log 2>&1 || rc=$?'
run "$WORK/wf"
assert_equals "0" "$RC" "keeping the exit code is fine"

test_start "other_commands_may_discard"
rm -rf "$WORK/wf"
workflow good './tools/maintenance/check-updates.sh || true'
run "$WORK/wf"
assert_equals "0" "$RC" "only the suite is checked"

test_start "a_discard_before_the_suite_is_not_its_own"
rm -rf "$WORK/wf"
workflow good './tools/maintenance/check-updates.sh || true; ./tests/framework/test_runner.sh'
run "$WORK/wf"
assert_equals "0" "$RC" "only a discard after the suite counts"

test_start "a_command_named_like_true_is_not_a_discard"
rm -rf "$WORK/wf"
workflow good './tests/framework/test_runner.sh || true_report "$?"'
run "$WORK/wf"
assert_equals "0" "$RC" "|| true_report runs a command"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
