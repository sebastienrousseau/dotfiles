#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test-kind: structural
# The man pages are build products (WP-B3.1, F18): tools/docs/gen_manpages.py
# writes them at build, release and chezmoi-apply time, so a committed copy
# can only drift. This checks the repository state, which no run can show.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  echo "SKIP: not a git checkout"
  echo "RESULTS:0:0:0"
  exit 0
fi

test_start "no_man_page_is_tracked"
assert_equals "" "$(git -C "$REPO_ROOT" ls-files '*.1' '*.1.tmpl')" "git ls-files '*.1' is empty"

test_start "generated_pages_are_ignored"
assert_true "git -C '$REPO_ROOT' check-ignore -q share/man/man1/dot.1" "share/man/man1/dot.1 is ignored"
assert_true "git -C '$REPO_ROOT' check-ignore -q share/man/man1/dot-system.1" "and a domain page"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
