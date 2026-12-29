#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The global commit-msg hook adds no branding footer (retired 2026-12-02),
# and adds the Assisted-by trailer only inside an agent session, only in
# the owner's own repositories, as a trailer git can parse.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

HOOK="${COMMIT_MSG_HOOK:-$REPO_ROOT/defaults/dot_config/git/hooks/executable_commit-msg}"
# Resolved (pwd -P): the hook compares `git rev-parse --show-toplevel`,
# which resolves symlinks such as macOS's /var, with $HOME.
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/commit-msg-attr.XXXXXX")" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# The retired footer's file, present as on a machine that still has it,
# with the "---" line the real one opens with: the hook must ignore it.
mkdir -p "$WORK/home/.euxis/data/config/branding" "$WORK/home/Code/Forks"
printf -- '---\nSIG LINE ONE\nSIG LINE TWO\n' >"$WORK/home/.euxis/data/config/branding/signature.txt"

# repo_with <dir> <url...>: a fresh repository at <dir> with one remote per
# URL; prints it.
repo_with() {
  local dir="$1" n=0 url
  shift
  mkdir -p "$dir"
  git -C "$dir" init -q
  for url in "$@"; do
    n=$((n + 1))
    git -C "$dir" remote add "r$n" "$url"
  done
  printf '%s\n' "$dir"
}
OWNED="$(repo_with "$WORK/owned" git@github.com:sebastienrousseau/dotfiles.git)"
REPO="$OWNED"

# hook <message> [VAR=value...]: run the hook on <message> in $REPO in a
# clean environment plus the given variables; print the result.
hook() {
  local message="$1"
  shift
  printf '%b' "$message" >"$WORK/msg"
  (cd "$REPO" && env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$PATH" GIT_CONFIG_NOSYSTEM=1 "$@" \
    bash "$HOOK" "$WORK/msg") >/dev/null 2>&1 || return $?
  cat "$WORK/msg"
}
AGENT=(CLAUDECODE=1 CLAUDE_MODEL=claude-test-1)

test_start "no_footer_outside_an_agent_session"
msg='feat: thing\n\nWhy the thing.\n\nSigned-off-by: Dev <dev@example.com>\n'
assert_equals "$(printf '%b' "$msg")" "$(hook "$msg")" "the message is left exactly as written"

test_start "no_footer_inside_an_agent_session"
got="$(hook 'feat: thing\n\nWhy.\n\nSigned-off-by: Dev <dev@example.com>\n' "${AGENT[@]}")"
assert_equals 0 "$(printf '%s\n' "$got" | grep -c 'SIG LINE')" "the retired signature is never added"
assert_equals 0 "$(printf '%s\n' "$got" | grep -c '^---$')" "no separator line that git am would cut at"

test_start "assisted_by_joins_the_trailer_block"
got="$(hook 'feat: thing\n\nWhy.\n\nSigned-off-by: Dev <dev@example.com>\n' "${AGENT[@]}")"
parsed="$(printf '%s\n' "$got" | git interpret-trailers --parse)"
assert_contains 'Assisted-by: Claude:claude-test-1' "$parsed" "git parses Assisted-by as a trailer"
assert_contains 'Signed-off-by: Dev <dev@example.com>' "$parsed" "and still parses the sign-off"

test_start "assisted_by_is_added_without_interpret_trailers"
# git before 2.13 has no --in-place, and says so with a failure.
mkdir -p "$WORK/oldgit"
printf '#!/bin/sh\n[ "$1" != interpret-trailers ] || exit 129\nexec "%s" "$@"\n' "$(type -P git)" >"$WORK/oldgit/git"
chmod +x "${WORK:?}/oldgit/git"
got="$(hook 'feat: thing\n\nWhy.\n' "${AGENT[@]}" PATH="$WORK/oldgit:$PATH")"
assert_equals $'feat: thing\n\nWhy.\n\nAssisted-by: Claude:claude-test-1' "$got" "it goes at the end, once"

test_start "assisted_by_is_added_once"
got="$(hook 'fix: thing\n\nAssisted-by: Claude:claude-test-1\n' "${AGENT[@]}")"
assert_equals 1 "$(printf '%s\n' "$got" | grep -c '^Assisted-by:')" "an existing trailer is not duplicated"

test_start "merge_commits_are_left_alone"
assert_equals "Merge branch 'topic'" "$(hook "Merge branch 'topic'\n" "${AGENT[@]}")" "no trailer on a merge message"

test_start "assisted_by_in_an_owned_repository_any_case"
REPO="$(repo_with "$WORK/owned-https" https://github.com/SebastienRousseau/other-project)"
assert_contains 'Assisted-by:' "$(hook 'fix: thing\n' "${AGENT[@]}")" "an https remote of the owner (any case) counts as owned"

test_start "assisted_by_skipped_in_a_third_party_repository"
REPO="$(repo_with "$WORK/third" git@github.com:someone-else/project.git)"
assert_equals 'fix: thing' "$(hook 'fix: thing\n' "${AGENT[@]}")" "no trailer when the remote belongs to someone else"

test_start "assisted_by_skipped_in_a_fork_with_an_upstream_remote"
REPO="$(repo_with "$WORK/fork" git@github.com:sebastienrousseau/project.git https://github.com/upstream-org/project.git)"
assert_equals 'fix: thing' "$(hook 'fix: thing\n' "${AGENT[@]}")" "no trailer when any remote is not the owner's"

test_start "assisted_by_skipped_under_code_forks"
REPO="$(repo_with "$WORK/home/Code/Forks/project" git@github.com:sebastienrousseau/project.git)"
assert_equals 'fix: thing' "$(hook 'fix: thing\n' "${AGENT[@]}")" "no trailer in ~/Code/Forks, whose branches go upstream"

test_start "assisted_by_skipped_without_a_remote"
REPO="$(repo_with "$WORK/bare")"
assert_equals 'fix: thing' "$(hook 'fix: thing\n' "${AGENT[@]}")" "no trailer in a repository with no remote"

test_start "owner_follows_git_config"
REPO="$(repo_with "$WORK/configured" git@github.com:someone-else/project.git)"
git -C "$REPO" config attribution.owner someone-else
assert_contains 'Assisted-by:' "$(hook 'fix: thing\n' "${AGENT[@]}")" "attribution.owner names the owner"
git -C "$REPO" config --unset attribution.owner
git -C "$REPO" config euxis.brandingOwner someone-else
assert_contains 'Assisted-by:' "$(hook 'fix: thing\n' "${AGENT[@]}")" "the old euxis.brandingOwner key still works"

test_start "assisted_by_skipped_outside_a_working_tree"
# A bare repository has no top level: the hook cannot tell whether it is
# under ~/Code/Forks, so it adds nothing, even with the owner's remote.
REPO="$WORK/bare-owned.git"
git init -q --bare "$REPO"
git -C "$REPO" remote add origin git@github.com:sebastienrousseau/project.git
assert_equals 'fix: thing' "$(hook 'fix: thing\n' "${AGENT[@]}")" "no trailer without a working tree"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
