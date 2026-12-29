#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/ci/check-doc-facts.py: the documents pass, and each statement that was
# once wrong is found when a page says it again.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-doc-facts.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-facts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# facts ROOT: the check's exit code and what it says.
facts() {
  local out rc=0
  out="$(python3 "$CHECK" --root "$1" 2>&1)" || rc=$?
  printf '%s:%s' "$rc" "$out"
}

test_start "the_documents_say_what_is_true"
assert_contains "0:doc facts:" "$(facts "$REPO_ROOT")" "every rule holds for this repository"

test_start "git_pull_is_no_way_to_update"
# install.sh's own clone: one release, no branch.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
git init -q -b main "$WORK/up"
git -C "$WORK/up" commit -q --allow-empty -m one
git -C "$WORK/up" tag v1
git -c advice.detachedHead=false clone -q --depth 1 --branch v1 "file://$WORK/up" "$WORK/installed"
git -C "$WORK/up" commit -q --allow-empty -m two
git -C "$WORK/up" tag v2
before="$(git -C "$WORK/installed" rev-parse HEAD)"
git -C "$WORK/installed" pull >/dev/null 2>&1
assert_equals "$before" "$(git -C "$WORK/installed" rev-parse HEAD)" "the reason for the rule: nothing moves"
mkdir -p "$WORK/pull/docs/archive"
echo 'cd ~/.dotfiles && git pull' | tee "$WORK/pull/docs/UP.md" >"$WORK/pull/docs/archive/OLD.md"
assert_equals '1:docs/UP.md:1: `git pull` updates nothing on an installed copy: say `dot update`' \
  "$(facts "$WORK/pull")" "a current page is named, an archived one is not"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
