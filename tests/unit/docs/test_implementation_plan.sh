#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The implementation plan lives in the repository (WP-D1, F48):
# docs/IMPLEMENTATION-PLAN.md exists, carries the template's title and
# fields, and its next-review date is not in the past. Runs the real
# check on the repository and on fixtures with a fixed "today".
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-implementation-plan.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# plan <as-of> <next-review>: a minimal plan in the 14-section standard shape.
plan() {
  cat >"$WORK/plan.md" <<MD
<!-- instructions -->

# dotfiles - Plan

| Field | Value |
| --- | --- |
| Status | Accepted |
| As of | $1 |
| Next review | $2 |

## 1. Status
## 2. Decisions
## 3. Snapshot
## 4. Commercial Lens
## 5. Scored Audit
## 6. Findings
## 7. The Plan
## 8. Risks and Trade-offs
## 9. Not to Build
## 10. Definition of Done
## 11. Method and Evidence
## 12. Family Members
## 13. Sources
## 14. Plan History
MD
}

# run <args...>: the check's exit code; its output in $OUT.
run() {
  local rc=0
  OUT="$(python3 "$CHECK" "$@" 2>&1)" || rc=$?
  echo "$rc"
}

test_start "plan_in_the_repository_passes"
rc="$(run --file "$REPO_ROOT/docs/IMPLEMENTATION-PLAN.md" --today "$(date -u +%F)")"
assert_equals "0" "$rc" "docs/IMPLEMENTATION-PLAN.md exists and is in date"

test_start "missing_plan_fails"
rc="$(run --file "$WORK/absent.md" --today 2026-12-02)"
OUT="$(python3 "$CHECK" --file "$WORK/absent.md" --today 2026-12-02 2>&1)"
assert_equals "1" "$rc" "no plan is an error"
assert_contains "absent.md" "$OUT" "the missing path is named"

test_start "next_review_in_the_past_fails"
plan 2026-12-01 2026-12-29
rc="$(run --file "$WORK/plan.md" --today 2026-12-30)"
OUT="$(python3 "$CHECK" --file "$WORK/plan.md" --today 2026-12-30 2>&1)"
assert_equals "1" "$rc" "a plan past its review date fails"
assert_contains "2026-12-29" "$OUT" "the stale date is named"

test_start "next_review_today_passes"
plan 2026-12-01 "2026-12-29, or at v0.2.562, whichever comes first"
rc="$(run --file "$WORK/plan.md" --today 2026-12-29)"
assert_equals "0" "$rc" "the review date itself is still in date"

test_start "as_of_in_the_future_fails"
plan 2026-12-31 2027-01-15
rc="$(run --file "$WORK/plan.md" --today 2026-12-02)"
assert_equals "1" "$rc" "a plan cannot be dated after today"

test_start "missing_field_fails"
plan 2026-12-01 2026-12-29
sed -i.bak '/Next review/d' "$WORK/plan.md"
rc="$(run --file "$WORK/plan.md" --today 2026-12-02)"
OUT="$(python3 "$CHECK" --file "$WORK/plan.md" --today 2026-12-02 2>&1)"
assert_equals "1" "$rc" "a plan without a next-review date fails"
assert_contains "Next review" "$OUT" "the missing field is named"

test_start "wrong_title_fails"
plan 2026-12-01 2026-12-29
sed -i.bak 's/^# dotfiles - Plan$/# dotfiles Implementation Plan/' "$WORK/plan.md"
rc="$(run --file "$WORK/plan.md" --today 2026-12-02)"
assert_equals "1" "$rc" "the template's title is required"

test_start "missing_required_heading_fails"
plan 2026-12-01 2026-12-29
sed -i.bak '/^## 14\. Plan History$/d' "$WORK/plan.md"
rc="$(run --file "$WORK/plan.md" --today 2026-12-02)"
assert_equals "1" "$rc" "missing any of the 14 required headings fails"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
