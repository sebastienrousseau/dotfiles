#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-release-funnel.py (P0.6 / F47).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-release-funnel.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/release-funnel.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cat >"$WORK/open.json" <<'JSON'
[
  {"number": 1518, "headRefName": "feat/v0.2.570", "baseRefName": "main"},
  {"number": 1519, "headRefName": "fix/topic", "baseRefName": "main"}
]
JSON

cat >"$WORK/no_release.json" <<'JSON'
[
  {"number": 1519, "headRefName": "fix/topic", "baseRefName": "main"}
]
JSON

test_start "topic_pr_to_main_blocked_while_release_pr_open"
err="$(python3 "$CHECK" --head fix/topic --base main --pr-number 1519 --open-prs-json "$WORK/open.json" 2>&1)"
rc=$?
assert_equals 1 "$rc" "topic PR targeting main fails when feat/v* PR is open"
assert_contains "#1518 (feat/v0.2.570)" "$err" "names the open release PR"

test_start "release_pr_itself_passes"
python3 "$CHECK" --head feat/v0.2.570 --base main --pr-number 1518 --open-prs-json "$WORK/open.json" >/dev/null 2>&1
assert_equals 0 $? "feat/v* PR targeting main passes"

test_start "topic_pr_targeting_release_branch_passes"
python3 "$CHECK" --head fix/topic --base feat/v0.2.570 --pr-number 1520 --open-prs-json "$WORK/open.json" >/dev/null 2>&1
assert_equals 0 $? "topic PR targeting feat/v* branch passes"

test_start "dependabot_pr_is_exempt"
python3 "$CHECK" --head dependabot/go/foo --base main --pr-number 1521 --open-prs-json "$WORK/open.json" >/dev/null 2>&1
assert_equals 0 $? "dependabot PR is exempt"

test_start "topic_pr_passes_when_no_release_pr_open"
python3 "$CHECK" --head fix/topic --base main --pr-number 1519 --open-prs-json "$WORK/no_release.json" >/dev/null 2>&1
assert_equals 0 $? "topic PR passes when no feat/v* PR is open"

test_summary
