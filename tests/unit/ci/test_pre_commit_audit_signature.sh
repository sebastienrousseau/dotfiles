#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The pre-commit audit's README signature check: when README.md is staged
# it must carry both signature lines, and the audit adds the footer when
# either is missing. When README.md is not staged the check does not run
# and the file is left alone. Runs the audit in a throwaway repository.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

AUDIT="$REPO_ROOT/scripts/git-hooks/pre-commit-audit.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/audit-sig.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

ARCHITECT='**THE ARCHITECT** ᛫ [Sebastien Rousseau](https://sebastienrousseau.com)'
ENGINE='**THE ENGINE** ᛞ [EUXIS](https://github.com/sebastienrousseau/euxis) ᛫ Enterprise Unified Execution Intelligence System'

# audit README_TEXT STAGED_FILE: a fresh repo with README.md holding
# README_TEXT and STAGED_FILE staged; runs the audit. Sets REPO and RESULT
# (what the signature check printed, empty when it did not run).
audit() {
  REPO="$(mktemp -d "$WORK/repo-XXXXXX")"
  git init -q "$REPO"
  printf '%s\n' "$1" >"$REPO/README.md"
  [[ "$2" == README.md ]] || printf 'x\n' >"$REPO/$2"
  git -C "$REPO" add "$2"
  RESULT="$( (cd "$REPO" && bash "$AUDIT" 2>&1) | sed -n 's/.*Checking README signature\.\.\. *//p' |
    sed 's/\x1b\[[0-9;]*m//g' | cut -d' ' -f1 | tr -d '\\n')"
}

test_start "a_signed_readme_passes_unchanged"
audit "$(printf '# Title\n\n%s\n%s' "$ARCHITECT" "$ENGINE")" README.md
assert_equals "PASSED" "$RESULT" "both lines present: PASSED"
assert_equals "$(printf '# Title\n\n%s\n%s' "$ARCHITECT" "$ENGINE")" "$(cat "$REPO/README.md")" "README.md untouched"

test_start "a_readme_missing_one_line_gets_the_footer"
audit "$(printf '# Title\n\n%s' "$ARCHITECT")" README.md
assert_equals "FIXED" "$RESULT" "the engine line missing: FIXED"
assert_contains "$ENGINE" "$(cat "$REPO/README.md")" "the footer adds it"

test_start "an_unstaged_readme_is_not_checked"
audit "# Title" notes.txt
assert_equals "" "$RESULT" "README.md not staged: no signature check"
assert_equals "# Title" "$(cat "$REPO/README.md")" "README.md untouched"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
