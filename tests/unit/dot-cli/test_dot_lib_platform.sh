#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Unit tests for dot/lib/platform.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

PLATFORM_FILE="$REPO_ROOT/lib/dot/platform.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "platform_file_exists"
assert_file_exists "$PLATFORM_FILE" "platform.sh should exist"

test_start "platform_returns_known_id"
platform_id="$(bash -lc "source '$PLATFORM_FILE'; dot_platform_id" 2>/dev/null || true)"
if [[ "$platform_id" == "macos" || "$platform_id" == "linux" || "$platform_id" == "wsl" || "$platform_id" == "unknown" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: returned '$platform_id'"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: unexpected value '$platform_id'"
fi

test_start "the_kernel_names_its_release"
release="$(bash -c 'source "$1"; _dot_kernel_release; printf %s "$REPLY"' _ "$PLATFORM_FILE")"
[[ -r /proc/sys/kernel/osrelease ]] && want="$(uname -r)" || want=""
assert_equals "$want" "$release" "as uname does, and nothing where there is no /proc"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
