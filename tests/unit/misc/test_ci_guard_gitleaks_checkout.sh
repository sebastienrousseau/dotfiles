#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

GUARD_SCRIPT="$REPO_ROOT/tools/ci/guard-gitleaks-checkout.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

mk_workflows() {
  local dir="$1"
  mkdir -p "$dir/.github/workflows"
}

test_start "guard_gitleaks_checkout_passes_fetch_depth_1"
tmp_ok="$(mktemp -d)"
mk_workflows "$tmp_ok"
cat >"$tmp_ok/.github/workflows/ci.yml" <<'EOF'
jobs:
  test:
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 1
      - uses: gitleaks/gitleaks-action@v2
EOF
cp "$tmp_ok/.github/workflows/ci.yml" "$tmp_ok/.github/workflows/security-enhanced.yml"
assert_exit_code 0 "cd '$tmp_ok' && bash '$GUARD_SCRIPT'"
rm -rf "$tmp_ok"

test_start "guard_gitleaks_checkout_fails_missing_fetch_depth_1"
tmp_missing="$(mktemp -d)"
mk_workflows "$tmp_missing"
cat >"$tmp_missing/.github/workflows/ci.yml" <<'EOF'
jobs:
  test:
    steps:
      - uses: actions/checkout@v4
      - uses: gitleaks/gitleaks-action@v2
EOF
cp "$tmp_missing/.github/workflows/ci.yml" "$tmp_missing/.github/workflows/security-enhanced.yml"
assert_exit_code 1 "cd '$tmp_missing' && bash '$GUARD_SCRIPT'"
rm -rf "$tmp_missing"

test_start "guard_gitleaks_checkout_fails_fetch_depth_0"
tmp_zero="$(mktemp -d)"
mk_workflows "$tmp_zero"
cat >"$tmp_zero/.github/workflows/ci.yml" <<'EOF'
jobs:
  test:
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - uses: gitleaks/gitleaks-action@v2
EOF
cp "$tmp_zero/.github/workflows/ci.yml" "$tmp_zero/.github/workflows/security-enhanced.yml"
assert_exit_code 1 "cd '$tmp_zero' && bash '$GUARD_SCRIPT'"
rm -rf "$tmp_zero"

test_start "guard_gitleaks_checkout_fails_without_a_checkout"
tmp_none="$(mktemp -d)"
mk_workflows "$tmp_none"
printf 'jobs:\n  test:\n    steps:\n      - uses: gitleaks/gitleaks-action@v2\n' |
  tee "$tmp_none/.github/workflows/ci.yml" >"$tmp_none/.github/workflows/security-enhanced.yml"
rc=0
out="$(cd "$tmp_none" && bash "$GUARD_SCRIPT" 2>&1)" || rc=$?
rm -rf "$tmp_none"
assert_equals "1" "$rc" "gitleaks with nothing checked out fails"
assert_contains "ERROR: .github/workflows/ci.yml:4 missing nearby checkout for gitleaks step." "$out" "names the line"
assert_contains "ERROR: .github/workflows/security-enhanced.yml:4 missing" "$out" "in both workflows"
assert_contains "Gitleaks checkout guard failed." "$out" "and the result"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
