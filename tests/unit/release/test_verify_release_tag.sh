#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# v0.2.558 was tagged with a key install.sh did not trust, and published:
# every install of it failed. The only signer check was the installer's own,
# run by users after the release. tools/ci/verify-release-tag.sh runs that
# same check (install.sh's verify_release_tag, its embedded signers) before
# the tag is pushed and on every pushed tag.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GATE="$REPO_ROOT/tools/ci/verify-release-tag.sh"
WORK="$(mktemp -d -t dot-verify-release-tag.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if ! command -v ssh-keygen >/dev/null 2>&1; then
  echo "SKIP: ssh-keygen is not installed"
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit 0
fi

ssh-keygen -q -t ed25519 -N '' -C trusted -f "$WORK/trusted" >/dev/null
ssh-keygen -q -t ed25519 -N '' -C other -f "$WORK/other" >/dev/null
printf 'tester@example.invalid namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$WORK/trusted.pub")" >"$WORK/signers"

R="$WORK/repo"
fixture_git() { git -C "$R" -c commit.gpgsign=false -c tag.gpgSign=false -c user.name=t -c user.email=tester@example.invalid -c gpg.format=ssh "$@"; }
git init -q "$R"
fixture_git commit -q --allow-empty -m one
fixture_git -c user.signingkey="$WORK/trusted" tag -s -m signed v1.0.0
fixture_git -c user.signingkey="$WORK/other" tag -s -m other v1.0.1
fixture_git tag -a -m unsigned v1.0.2

run_gate() { bash "$GATE" "$@" >"$WORK/out" 2>&1; }

test_start "gate_accepts_a_tag_signed_by_a_release_signer"
run_gate v1.0.0 "$R" "$WORK/signers"
assert_equals "0" "$?" "signed by the trusted key, HEAD at the tag"

test_start "gate_rejects_a_tag_signed_by_another_key"
run_gate v1.0.1 "$R" "$WORK/signers"
assert_equals "1" "$?" "the v0.2.558 case: a good signature from a key the installer does not trust"
assert_true "grep -q 'not signed by a release signer' '$WORK/out'" "says why"

test_start "gate_rejects_an_unsigned_tag"
run_gate v1.0.2 "$R" "$WORK/signers"
assert_equals "1" "$?" "annotated but unsigned"

test_start "gate_defaults_to_the_signers_embedded_in_install_sh"
run_gate v1.0.0 "$R"
assert_equals "1" "$?" "install.sh does not trust the throwaway key"

test_start "gate_rejects_a_missing_tag"
run_gate v9.9.9 "$R" "$WORK/signers"
assert_equals "1" "$?" "no such tag"

test_start "gate_needs_a_tag_argument"
run_gate
assert_equals "2" "$?" "usage error"

test_start "gate_defaults_to_the_current_directory"
(cd "$R" && bash "$GATE" v1.0.0 >"$WORK/out" 2>&1)
assert_equals "1" "$?" "one argument: checks HEAD here against install.sh's signers"
assert_true "grep -q 'not signed by a release signer' '$WORK/out'" "a verdict, not a usage error"

test_start "delete_on_failure_removes_a_rejected_tag"
run_gate --delete-on-failure v1.0.1 "$R" "$WORK/signers"
assert_equals "1" "$?" "still fails"
assert_equals "" "$(fixture_git tag -l v1.0.1)" "the untrusted tag is gone, so it cannot be pushed"

test_start "delete_on_failure_keeps_an_accepted_tag"
run_gate --delete-on-failure v1.0.0 "$R" "$WORK/signers"
assert_equals "0" "$?" "passes"
assert_equals "v1.0.0" "$(fixture_git tag -l v1.0.0)" "the good tag stays"

test_start "without_the_flag_a_rejected_tag_stays"
run_gate v1.0.2 "$R" "$WORK/signers"
assert_equals "v1.0.2" "$(fixture_git tag -l v1.0.2)" "CI never deletes tags"

test_start "delete_on_failure_still_needs_a_tag"
run_gate --delete-on-failure
assert_equals "2" "$?" "usage error"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
