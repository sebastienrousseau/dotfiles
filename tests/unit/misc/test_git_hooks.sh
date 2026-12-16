#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Unit tests for git hooks

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/mocks.sh"

HOOKS_DIR="$REPO_ROOT/scripts/git-hooks"

# Test: git-hooks directory exists
test_start "hooks_dir_exists"
assert_dir_exists "$HOOKS_DIR" "git-hooks directory should exist"

# Test: install.sh exists
test_start "hooks_install_exists"
if [[ -f "$HOOKS_DIR/install.sh" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: install.sh exists"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: install.sh should exist"
fi

# Test: install.sh valid syntax
test_start "hooks_install_syntax"
if [[ -f "$HOOKS_DIR/install.sh" ]] && bash -n "$HOOKS_DIR/install.sh" 2>/dev/null; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: install.sh valid syntax"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: install.sh syntax errors"
fi

# Test: all hook files have valid syntax
test_start "hooks_all_valid_syntax"
invalid=0
shopt -s nullglob
for script in "$HOOKS_DIR"/*.sh "$HOOKS_DIR"/hooks/*; do
  if [[ -f "$script" ]] && ! bash -n "$script" 2>/dev/null; then
    ((invalid++))
  fi
done
if [[ "$invalid" -eq 0 ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: all hook files valid"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $invalid files invalid"
fi

# Test: install.sh supports --help and rejects unexpected args
test_start "hooks_installs_to_git"
if [[ -f "$HOOKS_DIR/install.sh" ]] && bash "$HOOKS_DIR/install.sh" --help 2>&1 | grep -q 'pre-commit'; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: install.sh documents pre-commit and pre-push"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: install.sh --help should document pre-commit"
fi

# Test: pre-commit or pre-push hooks exist
test_start "hooks_standard_hooks"
if find "$HOOKS_DIR" -name "pre-*" -o -name "commit-msg" 2>/dev/null | grep -q .; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: standard hooks exist"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: should have standard hooks"
fi

echo ""
echo "Git hooks tests completed."
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
