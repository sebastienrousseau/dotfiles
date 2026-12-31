#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031
# Integration tests for health dashboard (plugins/doctor/libexec/health.sh)
# health-check.sh was consolidated into health.sh; this test validates health.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

HEALTH_SCRIPT="$REPO_ROOT/plugins/doctor/libexec/health.sh"

run_health_with_timeout() {
  local timeout_cmd=""
  timeout_cmd="$(command -v timeout || command -v gtimeout || true)"
  if [[ -n "$timeout_cmd" ]]; then
    "$timeout_cmd" 30 bash "$HEALTH_SCRIPT" >/dev/null 2>&1
    return $?
  fi
  bash "$HEALTH_SCRIPT" >/dev/null 2>&1
}

# ── Script existence and structure ──────────────────────────────

test_start "health_check_exists"
assert_file_exists "$HEALTH_SCRIPT" "health.sh should exist"

test_start "health_check_executable"
if [[ -r "$HEALTH_SCRIPT" ]]; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: health.sh is readable"
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: health.sh should be readable"
fi

# ── Execution in sandbox ───────────────────────────────────────

test_start "health_check_runs_without_crash"
exit_code=0
run_health_with_timeout || exit_code=$?
# Health check may return 1 for failures — that's OK, we just want no crash (exit > 1)
if [[ $exit_code -le 1 ]]; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: exits cleanly (code=$exit_code)"
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: unexpected exit code $exit_code"
fi

# ── Summary ────────────────────────────────────────────────────

echo ""
echo "Health check integration tests completed."
print_summary
