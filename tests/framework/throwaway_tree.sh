# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# throwaway_tree DIR: a copy of the code in DIR, in a git repository of its
# own, for tests of commands that move a branch or replace a checkout's files
# (dot doctor rollback git-reset, dot doctor restore --git). Should such a
# command ever take the checkout it runs from for the one it works on, it
# finds this copy and not the developer's repository. A coverage run counts
# the copy's lines for the originals, by COV_ROOT.
# Needs REPO_ROOT, and a DIR outside it.

throwaway_tree() {
  mkdir -p "$1/scripts" "$1/plugins/doctor"
  cp -R "$REPO_ROOT/bin" "$REPO_ROOT/lib" "$1/"
  cp -R "$REPO_ROOT/scripts/ops" "$1/scripts/"
  cp -R "$REPO_ROOT/plugins/doctor/libexec" "$1/plugins/doctor/"
  throwaway_git "$1" init -q -b main
  throwaway_git "$1" add -A
  throwaway_git "$1" commit -q -m copy
  throwaway_git "$1" tag v0.0.1
  throwaway_git "$1" commit -q --allow-empty -m "since the release"
  # The commit and the stashes it must still have at the end.
  THROWAWAY_TREE="$1"
  THROWAWAY_HEAD="$(throwaway_git "$1" rev-parse HEAD)"
  [[ -z "${COV_ROOT:-}" ]] || export COV_ROOT="$1"
}

throwaway_git() {
  local dir="$1"
  shift
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$dir" -c user.name=t \
    -c user.email=t@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false "$@"
}

# throwaway_untouched: true when no command changed the copy it ran from.
throwaway_untouched() {
  [[ "$(throwaway_git "$THROWAWAY_TREE" rev-parse HEAD)" == "$THROWAWAY_HEAD" ]] &&
    [[ -z "$(throwaway_git "$THROWAWAY_TREE" stash list)$(throwaway_git "$THROWAWAY_TREE" status --porcelain)" ]]
}
