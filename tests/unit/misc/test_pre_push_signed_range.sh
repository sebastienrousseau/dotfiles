#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# scripts/git-hooks/pre-push signature step, run against real git: an
# ephemeral SSH signing key, a bare "origin" whose history holds an unsigned
# commit (as main does), and pushes of new and existing branches. A new
# branch is checked for the commits it sends, not for all of history.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

HOOK="${HOOK:-$REPO_ROOT/scripts/git-hooks/pre-push}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/pre-push-range.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

if ! command -v ssh-keygen >/dev/null 2>&1; then
  echo "SKIP: ssh-keygen is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

export HOME="$WORK/home" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
ssh-keygen -q -t ed25519 -N '' -C t@example.invalid -f "$WORK/key" >/dev/null
printf 't@example.invalid %s\n' "$(cat "$WORK/key.pub")" >"$WORK/allowed"
git config --global user.name T
git config --global user.email t@example.invalid
git config --global gpg.format ssh
git config --global user.signingkey "$WORK/key"
git config --global gpg.ssh.allowedSignersFile "$WORK/allowed"
git config --global init.defaultBranch main
git config --global core.hooksPath /dev/null

git init -q --bare "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/repo" 2>/dev/null
cd "$WORK/repo" || exit 1
mkdir -p scripts/qa
# The audit steps after the signature check pass, so the exit status is the
# signature step's alone.
for s in reliability-audit.sh check-version-consistency.sh; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"scripts/qa/$s"
done
git add scripts && git commit -q -S -m signed-root
git commit -q --allow-empty --no-gpg-sign -m unsigned-on-main
git push -q origin main

# commit <signed|unsigned> <msg>: a new commit on the current branch.
commit() {
  if [[ "$1" == signed ]]; then
    git commit -q --allow-empty -S -m "$2"
  else
    git commit -q --allow-empty --no-gpg-sign -m "$2"
  fi
}

# hook <local-sha> <remote-sha>: run the hook for one ref update; prints
# "rc|first stderr line".
hook() {
  local out rc=0
  out="$(printf 'refs/heads/x %s refs/heads/x %s\n' "$1" "$2" |
    bash "$HOOK" origin "$WORK/origin.git" 2>&1 >/dev/null)" || rc=$?
  printf '%s|%s' "$rc" "$(printf '%s\n' "$out" | grep -m1 'unsigned' || true)"
}
ZERO=0000000000000000000000000000000000000000

test_start "new_branch_skips_unsigned_history_already_on_the_remote"
git switch -q -c feat-ok
commit signed work
assert_equals "0|" "$(hook "$(git rev-parse HEAD)" "$ZERO")" \
  "a new branch of signed commits pushes over main's unsigned history"

test_start "new_branch_with_an_unsigned_commit_is_blocked"
git switch -q -c feat-bad main
commit unsigned bad
bad="$(git rev-parse HEAD)"
commit signed after
assert_equals "1|Blocked: unsigned commit $bad" "$(hook "$(git rev-parse HEAD)" "$ZERO")" \
  "an unsigned commit the new branch sends is still blocked"

test_start "update_of_an_existing_branch_checks_its_new_commits"
git switch -q main
commit unsigned late
assert_equals "1|Blocked: unsigned commit $(git rev-parse HEAD)" \
  "$(hook "$(git rev-parse HEAD)" "$(git rev-parse origin/main)")" \
  "an unsigned commit on top of the remote tip is blocked"

test_start "unknown_remote_tip_checks_what_no_remote_holds"
git switch -q feat-ok
assert_equals "0|" "$(hook "$(git rev-parse HEAD)" 1111111111111111111111111111111111111111)" \
  "an unfetched remote tip falls back to the commits no remote-tracking ref has"

test_start "known_remote_tip_checks_its_range_without_tracking_refs"
# A push to a URL, or a clone with no remote-tracking refs: the remote tip is
# known locally, so only the commits after it are checked, not all history.
git clone -q "$WORK/origin.git" "$WORK/bare-refs"
cd "$WORK/bare-refs" || exit 1
git for-each-ref --format='%(refname)' refs/remotes | while read -r r; do git update-ref -d "$r"; done
tip="$(git rev-parse HEAD)"
commit signed more
assert_equals "0|" "$(hook "$(git rev-parse HEAD)" "$tip")" \
  "the unsigned commit below the remote tip is not this push's"
cd "$WORK/repo" || exit 1

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
