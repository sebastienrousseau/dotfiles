#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tools/docs/check-manual.sh: the committed manual passes, and in a tree with
# the same pages and one line in each, a missing page, a dead link and, with --strict, an undocumented command, a
# lint or a spelling finding fail. markdownlint and codespell are stubs.
#
# The checker takes the tree it is in as the repository: that tree links to it,
# and it runs by its path from there (coverage traces resolve that path
# against the repository).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/check-manual.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
TREE="$WORK/tree" STUBS="$WORK/stubs"
MANUAL="$TREE/docs/manual"
mkdir -p "$TREE/tools" "$TREE/docs" "$STUBS"
ln -s "$REPO_ROOT/tools/docs" "$TREE/tools/docs"
SYS="$(path_without "$WORK/sys" markdownlint markdownlint-cli2 codespell)"

# reset_manual: the pages of the manual, and tools that find nothing.
reset_manual() {
  local page
  rm -rf "${MANUAL:?}"
  while IFS= read -r page; do
    mkdir -p "$(dirname "$MANUAL/$page")"
    echo "# Page" >"$MANUAL/$page"
  done < <(cd "$REPO_ROOT/docs/manual" && find . -name '*.md')
  printf '#!/bin/sh\nexit 0\n' | tee "$STUBS/codespell" >"$STUBS/markdownlint-cli2"
  chmod +x "$STUBS/codespell" "$STUBS/markdownlint-cli2"
}
# check ARGS...: sets rc and out.
check() {
  rc=0
  out="$(cd "$TREE" && PATH="${CHECK_PATH:-$STUBS:$SYS}" bash tools/docs/check-manual.sh "$@" 2>&1)" || rc=$?
}

test_start "the_committed_manual_passes"
rc=0
out="$(bash "$REPO_ROOT/tools/docs/check-manual.sh" 2>&1)" || rc=$?
assert_equals "0" "$rc" "in the repository"
assert_contains "all checks passed" "$out" "and says so"
reset_manual
check
assert_equals "0" "$rc" "and in the tree"
for line in "all required files present" "all internal links resolve" "markdown clean" "no typos detected"; do
  assert_contains "✓ $line" "$out" "$line"
done

test_start "a_missing_page_fails"
rm "$MANUAL/04-cookbook/03-faq.md"
check
assert_equals "1" "$rc" "exit 1"
assert_contains "FAIL: missing required file: 04-cookbook/03-faq.md" "$out" "the page is named"

test_start "a_dead_link_fails"
reset_manual
printf '\n[top](/docs/manual/00-introduction.md) [part](00-introduction.md#x) [up](01-concepts/../00-introduction.md)\n' \
  >>"$MANUAL/00-introduction.md"
check
assert_equals "0" "$rc" "links from the root, to a heading and through .. are followed"
printf '\n[gone](01-concepts/99-gone.md)\n' >>"$MANUAL/00-introduction.md"
check
assert_equals "1" "$rc" "a dead one is exit 1"
assert_contains "FAIL: broken link in 00-introduction.md: [gone](01-concepts/99-gone.md)" "$out" "with its page and target"

test_start "a_list_of_pages_that_breaks_off_fails"
reset_manual
mkdir -p "${WORK:?}/half"
printf '#!/bin/sh\n[ -z "${IN_STUB:-}" ] || exit 99\nexport IN_STUB=1\n"%s" "$@" | head -n 1\nexit 2\n' "$(type -P find)" >"${WORK:?}/half/find"
chmod +x "${WORK:?}/half/find"
CHECK_PATH="$WORK/half:$STUBS:$SYS" check
assert_equals "1" "$rc" "whatever the pages that were read say"
assert_contains "the link check is not complete" "$out" "and says why"

test_start "every_check_runs_whatever_fails"
reset_manual
rm "$MANUAL/04-cookbook/03-faq.md"
printf '\n[gone](01-concepts/99-gone.md)\n' >>"$MANUAL/00-introduction.md"
check
assert_equals "1" "$rc" "exit 1"
assert_contains "broken link in 00-introduction.md" "$out" "a missing page does not hide a dead link"
assert_contains "all referenced commands documented" "$out" "nor the checks after both"
assert_contains "no typos detected" "$out" "to the last"
assert_contains "[check] FAILED: 2 issue(s)" "$out" "and the summary counts them"

# finding NAME MESSAGE: what was just broken is a warning, and with --strict
# a failure.
finding() {
  check
  assert_equals "0" "$rc" "$1 is a warning"
  assert_contains "WARN: $2" "$out" "that is shown"
  check --strict
  assert_equals "1" "$rc" "$1 fails with --strict"
  assert_contains "[check] FAILED: " "$out" "and is counted"
}
test_start "undocumented_commands"
reset_manual
printf '# CLI\n\n### `dot sync`\n' >"$MANUAL/03-reference/01-dot-cli.md"
printf '\nRun `dot sync`, then `dot frobnicate`.\n' >>"$MANUAL/00-introduction.md"
finding "an undocumented command" "commands referenced but not documented in CLI reference:"
assert_contains "    - dot frobnicate" "$out" "the command is listed"
assert_not_contains "    - dot sync" "$out" "a documented one is not"

test_start "without_the_cli_reference"
reset_manual
rm "$MANUAL/03-reference/01-dot-cli.md"
check
assert_equals "1" "$rc" "the missing page fails"
assert_contains "WARN: CLI reference missing" "$out" "the command check says that it cannot compare"
assert_not_contains "referenced commands" "$out" "and claims nothing"

test_start "lint_findings"
reset_manual
printf '#!/bin/sh\necho "MD001 heading levels"\nexit 1\n' >"$STUBS/markdownlint-cli2"
finding "a markdownlint finding" "markdown lint reported issues"
assert_contains "MD001 heading levels" "$out" "the finding is shown"

test_start "spelling_findings"
reset_manual
printf '#!/bin/sh\necho "wrong ==> right"\nexit 65\n' >"$STUBS/codespell"
finding "a typo" "codespell found possible typos"
assert_contains "wrong ==> right" "$out" "the typo is shown"

test_start "missing_tools"
reset_manual
CHECK_PATH="$SYS" finding "a missing tool" "skipping markdown lint (markdownlint not installed)"
assert_contains "WARN: skipping spell check (codespell not installed)" "$out" "for each tool"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
