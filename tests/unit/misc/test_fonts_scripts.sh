#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Unit tests for fonts scripts

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/mocks.sh"

FONTS_DIR="$REPO_ROOT/scripts/fonts"

# Test: fonts directory exists
test_start "fonts_dir_exists"
assert_dir_exists "$FONTS_DIR" "fonts directory should exist"

# Test: install-nerd-fonts.sh exists
test_start "fonts_nerd_install_exists"
if [[ -f "$FONTS_DIR/install-nerd-fonts.sh" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: install-nerd-fonts.sh exists"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: install-nerd-fonts.sh should exist"
fi

# Test: install-nerd-fonts.sh valid syntax
test_start "fonts_nerd_install_syntax"
if [[ -f "$FONTS_DIR/install-nerd-fonts.sh" ]] && bash -n "$FONTS_DIR/install-nerd-fonts.sh" 2>/dev/null; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: valid syntax"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: syntax errors"
fi

# Test: --help runs and documents font installation
test_start "fonts_help_documents_usage"
help_out="$(bash "$FONTS_DIR/install-nerd-fonts.sh" --help 2>&1 || true)"
assert_contains "Font" "$help_out" "install-nerd-fonts.sh --help prints font usage"

echo ""
echo "Fonts scripts tests completed."
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
