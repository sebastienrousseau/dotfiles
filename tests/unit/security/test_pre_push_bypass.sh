#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression test for the pre-push audit bypass semantics.
#
# Validates that:
#   1. The legacy DOTFILES_SKIP_PRE_PUSH_AUDIT=1 is now REJECTED with a clear
#      migration message (was opt-out; now hard error).
#   2. The new DOTFILES_ALLOW_UNSKIPPED_PUSH=1 is the only valid bypass.
#   3. Every bypass writes a line to the audit-bypass.log under XDG_STATE_HOME.
#
# Regression for: GH-871

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

HOOK="$REPO_ROOT/scripts/git-hooks/pre-push"

# -----------------------------------------------------------------------------
# Structural checks
# -----------------------------------------------------------------------------

test_start "hook_exists"
assert_file_exists "$HOOK" "pre-push hook should exist"

test_start "hook_executable"
if [[ -x "$HOOK" ]]; then
  assert_exit_code 0 "true"
else
  assert_exit_code 0 "false  # hook is not executable"
fi

# -----------------------------------------------------------------------------
# Behavioural checks
# Build a synthetic git environment so we can run the hook end-to-end without
# polluting the real repo.
# -----------------------------------------------------------------------------

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

(
  cd "$tmpdir"
  git init -q
  git config user.name "test"
  git config user.email "test@example.com"
  git config commit.gpgsign false # signing is tested elsewhere
  echo "x" >a.txt
  git add a.txt
  git commit -q -m "initial"
)

# Synthetic input that the hook reads on stdin: <local_ref local_sha remote_ref remote_sha>
# All-zero local_sha makes step 1 (signed-commit verification) skip via the
# hook's own "nothing to verify" continue. We're testing steps 2+3 only;
# signed-commit verification is covered by other tests.
ZERO="0000000000000000000000000000000000000000"
STDIN_LINE="refs/heads/main $ZERO refs/heads/main $ZERO"

# Test 1: legacy var → must FAIL with migration message
test_start "legacy_var_rejected"
# Capture combined stdout+stderr; trailing `|| true` keeps the command
# substitution from inheriting the hook's intentional non-zero exit.
# (Restructured from a single `cd ... && ... || true` chain because
# Codacy reads that as the A&&B||C antipattern.)
output=$(
  cd "$tmpdir" || exit 1
  XDG_STATE_HOME="$tmpdir/.state" \
    DOTFILES_SKIP_PRE_PUSH_AUDIT=1 \
    bash "$HOOK" <<<"$STDIN_LINE" 2>&1 || true
)
if echo "$output" | grep -q "DOTFILES_SKIP_PRE_PUSH_AUDIT is no longer honored"; then
  assert_exit_code 0 "true"
else
  echo "Expected migration message; got: $output" >&2
  assert_exit_code 0 "false"
fi

# Test 2: legacy var → must exit non-zero
test_start "legacy_var_exits_nonzero"
set +e
(cd "$tmpdir" &&
  XDG_STATE_HOME="$tmpdir/.state" \
    DOTFILES_SKIP_PRE_PUSH_AUDIT=1 \
    bash "$HOOK" <<<"$STDIN_LINE" >/dev/null 2>&1)
rc=$?
set -e
if [[ $rc -ne 0 ]]; then
  assert_exit_code 0 "true"
else
  assert_exit_code 0 "false  # legacy var did not cause non-zero exit"
fi

# Test 3: new var → bypass succeeds AND logs to the bypass log
test_start "new_var_writes_log"
rm -rf "$tmpdir/.state"
(
  cd "$tmpdir" || exit 1
  XDG_STATE_HOME="$tmpdir/.state" \
    DOTFILES_ALLOW_UNSKIPPED_PUSH=1 \
    DOTFILES_BYPASS_REASON="test fixture" \
    bash "$HOOK" <<<"$STDIN_LINE" >/dev/null 2>&1
) || true
log="$tmpdir/.state/dot/security/audit-bypass.log"
if [[ -s "$log" ]] && grep -q "reason=test fixture" "$log"; then
  assert_exit_code 0 "true"
else
  echo "Expected log entry at $log with reason=test fixture; got:" >&2
  if [[ -f "$log" ]]; then
    cat "$log" >&2
  else
    echo "(log file not created)" >&2
  fi
  assert_exit_code 0 "false"
fi

# Test 3b: the bypass is a bypass: the push goes ahead
test_start "new_var_bypass_exits_zero"
set +e
(cd "$tmpdir" &&
  XDG_STATE_HOME="$tmpdir/.state" \
    DOTFILES_ALLOW_UNSKIPPED_PUSH=1 \
    bash "$HOOK" <<<"$STDIN_LINE" >/dev/null 2>&1)
rc=$?
set -e
assert_equals "0" "$rc" "DOTFILES_ALLOW_UNSKIPPED_PUSH=1 lets the push proceed"

# Test 4: new var without DOTFILES_BYPASS_REASON should still work and record a default reason
test_start "new_var_default_reason"
rm -rf "$tmpdir/.state"
(
  cd "$tmpdir" || exit 1
  XDG_STATE_HOME="$tmpdir/.state" \
    DOTFILES_ALLOW_UNSKIPPED_PUSH=1 \
    bash "$HOOK" <<<"$STDIN_LINE" >/dev/null 2>&1
) || true
if grep -q "reason=no reason given" "$tmpdir/.state/dot/security/audit-bypass.log"; then
  assert_exit_code 0 "true"
else
  assert_exit_code 0 "false  # default reason not recorded"
fi

# Test 5: what the log keeps, and what the user sees
test_start "bypass_log_names_the_branch_and_the_remote"
rm -rf "$tmpdir/.state"
git -C "$tmpdir" remote add origin https://example.invalid/repo.git
warning="$(
  cd "$tmpdir" || exit 1
  XDG_STATE_HOME="$tmpdir/.state" DOTFILES_ALLOW_UNSKIPPED_PUSH=1 bash "$HOOK" <<<"$STDIN_LINE" 2>&1
)" || true
branch="$(git -C "$tmpdir" rev-parse --abbrev-ref HEAD)"
assert_contains "	branch=$branch	remote=https://example.invalid/repo.git	reason=" "$(cat "$log")" "one tab-separated record"
assert_equals "WARN: pre-push audit bypassed (logged to $log)" "$warning" "and a warning with the log's path"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
