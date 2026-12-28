#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# git_current_branch and git_primary_branch, which gcode and others build
# on, in real repositories: one name, once, and the right one.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/git-branch.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/.gitconfig"
git config --global user.name t
git config --global user.email t@example.org
git config --global commit.gpgsign false

# in_repo FUNCTION: what it prints there, each line ended with a `;`.
in_repo() {
  "$BASH" -c 'cd "$1" && source "$2" && "$3"' _ "$WORK/repo" \
    "$REPO_ROOT/defaults/.chezmoitemplates/aliases/git/git.aliases.sh" "$1" 2>&1 | tr '\n' ';'
}
# repo BRANCH...: a new repository with these branches, on the first.
repo() {
  rm -rf "${WORK:?}/repo"
  git init -q "$WORK/repo"
  git -C "$WORK/repo" symbolic-ref HEAD "refs/heads/$1"
  git -C "$WORK/repo" commit -q --allow-empty -m one
  local branch
  for branch in "${@:2}"; do git -C "$WORK/repo" branch "$branch"; done
}

test_start "git_current_branch"
repo topic/one main
assert_equals "topic/one;" "$(in_repo git_current_branch)" "prints its name once"
rm -rf "${WORK:?}/repo" && mkdir "$WORK/repo"
assert_equals "" "$(in_repo git_current_branch)" "and nothing outside a repository"

test_start "git_primary_branch"
repo topic main master
assert_equals "main;" "$(in_repo git_primary_branch)" "main, where there is one"
repo topic master
assert_equals "master;" "$(in_repo git_primary_branch)" "master, where there is no main"
repo topic
assert_equals "main;" "$(in_repo git_primary_branch)" "main, where there is neither"
repo topic main master
git -C "$WORK/repo" update-ref refs/remotes/origin/trunk HEAD
git -C "$WORK/repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
assert_equals "trunk;" "$(in_repo git_primary_branch)" "the remote's default branch before either"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
