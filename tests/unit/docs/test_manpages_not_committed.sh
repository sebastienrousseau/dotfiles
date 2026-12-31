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

test_start "no_generated_man_page_is_tracked"
# What is there is written by hand, beside the program that it is for.
assert_equals "" "$(git -C "$REPO_ROOT" ls-files '*.1' '*.1dot' '*.1.tmpl' |
  grep -vE '^defaults/dot_local/share/(dot-[a-z-]+)/man/\1\.1$')" "git ls-files names no other page"

test_start "generated_pages_are_ignored"
assert_true "git -C '$REPO_ROOT' check-ignore -q share/man/man1/dot.1" "share/man/man1/dot.1 is ignored"
assert_true "git -C '$REPO_ROOT' check-ignore -q share/man/man1/dot-system.1dot" "and a domain page"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
