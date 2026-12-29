#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Tests for zsh bookmark completion setup

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

COMPLETION_FILE="$REPO_ROOT/defaults/.chezmoitemplates/aliases/cd/cd-completion.aliases.sh"

test_start "zsh_completion_file_exists"
assert_file_exists "$COMPLETION_FILE" "cd completion template should exist"

if command -v zsh >/dev/null 2>&1; then
  tmp_bookmarks="$(mktemp)"
  printf "proj:%s\nwork:%s\n" "$HOME" "$HOME" >"$tmp_bookmarks"

  test_start "zsh_completion_source"
  # No start files, no dump in the home folder, and no question about folders
  # others can write to: another test or runner changes all three.
  assert_exit_code 0 "zsh -f -c 'set -e; autoload -U compinit; compinit -u -D; BOOKMARK_FILE=\"$tmp_bookmarks\"; source \"$COMPLETION_FILE\"; typeset -f _bookmark_complete_zsh >/dev/null'"

  rm -f "$tmp_bookmarks"
else
  test_start "zsh_completion_source"
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: zsh not available, skipped"
fi

echo ""
echo "CD completion zsh tests completed."
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
