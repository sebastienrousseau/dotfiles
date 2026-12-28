#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# gbd in a real repository: which branches it deletes, which it keeps, and
# that a refusal deletes none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/gbd.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$WORK/home/.gitconfig"
mkdir -p "$HOME" "$WORK/empty"
git config --global user.name t
git config --global user.email t@example.org
git config --global commit.gpgsign false

branches() { git for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '; }

# gbd DIR ARGS...: run it in DIR; exit status, stdout and stderr in RC, OUT, ERR.
gbd() {
  local dir="$1"
  shift
  RC=0
  OUT="$(cd "$dir" && PATH="${TOOLS:-$PATH}" "$BASH" "$REPO_ROOT/defaults/dot_local/bin/executable_gbd" "$@" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
}

# fresh: a repository on `work`, with `side` checked out in another worktree.
fresh() {
  cd "$WORK" && rm -rf "${WORK:?}/repo" "${WORK:?}/side"
  git init -q repo && cd repo || exit 1
  git symbolic-ref HEAD refs/heads/main
  git commit -q --allow-empty -m one
  local branch
  for branch in master dev one two work-2; do git branch "$branch"; done
  git worktree add -q -b side "$WORK/side" 2>/dev/null
  git checkout -q -b work
}
ALL="dev main master one side two work work-2 "
KEPT="main master side work "

test_start "gbd_dry_run"
fresh
gbd . --dry-run
assert_equals "0 Would delete:
    dev
    one
    two
    work-2" "$RC $OUT" "it lists what would go"
gbd . "(main|dev)" --dry-run
assert_equals "0 Would delete:
    master
    one
    two
    work-2" "$RC $OUT" "all but the branches a pattern keeps"
gbd . "" --dry-run
assert_not_contains "master" "$OUT" "an empty pattern is the default one"
assert_equals "$ALL" "$(branches)" "and deletes nothing"

test_start "gbd_deletes"
gbd .
assert_equals "0 $KEPT" "$RC $(branches)" "all but main, master and what is checked out: $ERR"
gbd .
assert_equals "0 No branches to delete." "$RC $OUT" "and then has nothing to do"
fresh
gbd . "(main|one)"
assert_equals "0 main one side work " "$RC $(branches)" "a pattern replaces the default"

test_start "gbd_detached_head"
fresh
git checkout -q --detach
gbd .
assert_equals "0 main master side " "$RC $(branches)" "no branch is current: $ERR"

test_start "gbd_refuses"
fresh
USAGE="Usage: gbd [whitelist-pattern] [--dry-run]"
while IFS='|' read -r first second bad; do
  gbd . "$first" ${second:+"$second"}
  assert_equals "2 " "$RC $OUT" "'$first' '$second' exits 2"
  assert_contains "Unknown option: $bad
$USAGE" "$ERR" "and names $bad"
done <<'EOF_OPTIONS'
--dry||--dry
-n||-n
(main)|--dry|--dry
(main)|dev|dev
EOF_OPTIONS
gbd . '('
assert_equals "1  Invalid whitelist pattern: (" "$RC $OUT $ERR" "a pattern that is not one"
gbd "$HOME"
assert_equals "1  gbd: not a git repository" "$RC $OUT $ERR" "outside a repository"
TOOLS="$WORK/empty" gbd .
assert_equals "1  gbd requires git" "$RC $OUT $ERR" "without git"
for option in -h --help; do
  gbd "$HOME" "$option"
  assert_equals "0 $USAGE" "$RC ${OUT%%$'\n'*}" "$option is no failure, anywhere"
done
assert_equals "$ALL" "$(branches)" "none of them deletes a branch"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
