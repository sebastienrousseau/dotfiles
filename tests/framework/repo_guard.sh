# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A test run leaves the repository it runs from as it was: the same commit and
# branch checked out, the same stashes. On 2026-12-29 a test of `dot doctor
# rollback git-reset` reached the developer's own checkout, stashed a day of
# uncommitted work and moved the branch back to the last release, and the run
# said nothing. Sourced by test_runner.sh.

# repo_state DIR: what a test must not change in the repository DIR, a line for
# each fact. Nothing for a DIR that is not itself a repository (a fixture).
# Worktrees share one stash list, so an entry that another branch made there
# meanwhile is left out.
repo_state() {
  local top branch
  top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 0
  [[ "$(cd "$top" && pwd -P)" == "$(cd "$1" && pwd -P)" ]] || return 0
  branch="$(git -C "$1" symbolic-ref -q --short HEAD)" || branch="(no branch)"
  printf 'commit: %s\n' "$(git -C "$1" rev-parse -q --verify HEAD)"
  printf 'branch: %s\n' "$branch"
  git -C "$1" stash list --format='stash: %H %gs' | awk -v on="On $branch:" '
    { said = $0; sub(/^stash: [0-9a-f]+ (WIP )?/, "", said); sub(/^on /, "On ", said) }
    said !~ /^On / || index(said, on) == 1'
}

# repo_unchanged DIR BEFORE: true while repo_state still answers BEFORE. Else
# it says what changed and how to get the work back.
repo_unchanged() {
  local after
  after="$(repo_state "$1")"
  [[ "$after" != "$2" ]] || return 0
  {
    printf '\nThis repository changed while the tests ran: %s\n' "$1"
    diff <(printf '%s\n' "$2") <(printf '%s\n' "$after") | sed -n 's/^</  before: /p; s/^>/  now:    /p'
    printf 'A test may have reached the real checkout. Do not commit or run the tests again yet:\n'
    printf 'git reflog and git stash list show where the work is. If you made the change\n'
    printf 'yourself (a commit, a checkout), run the tests once more.\n'
  } >&2
  return 1
}
