#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# ~/.gitconfig (defaults/modify_dot_gitconfig) tolerates `gh auth setup-git`
# rewriting credential helpers on disk without halting non-interactive
# `dot system update` at chezmoi's "has changed since chezmoi last wrote it"
# prompt (EOF, exit 1), resets inherited OS keychain helpers before gh/glab,
# covers gist.github.com, and preserves credential sections for extra hosts.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHEZMOI_BIN="$(command -v chezmoi || true)"
if [[ -z "$CHEZMOI_BIN" ]] || ! command -v git >/dev/null 2>&1; then
  test_start "gitconfig_requires_chezmoi_and_git"
  assert_true "true" "skipped: chezmoi or git not installed"
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit 0
fi

SB="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/gitconfig-gh.XXXXXX")" && pwd)"
trap 'rm -rf "$SB"' EXIT
mkdir -p "$SB/old/defaults" "$SB/new/defaults/.chezmoitemplates"
echo defaults >"$SB/old/.chezmoiroot"
echo defaults >"$SB/new/.chezmoiroot"
cp -R "$REPO_ROOT/defaults/.chezmoitemplates/"* "$SB/new/defaults/.chezmoitemplates/"
cp -R "$REPO_ROOT/defaults/.theme-manifest" "$SB/new/defaults/.theme-manifest"
cp "$REPO_ROOT/defaults/.chezmoidata.toml" "$SB/new/defaults/"
if [[ -f "$REPO_ROOT/defaults/modify_dot_gitconfig" ]]; then
  cp "$REPO_ROOT/defaults/modify_dot_gitconfig" "$SB/new/defaults/"
elif [[ -f "$REPO_ROOT/defaults/dot_gitconfig.tmpl" ]]; then
  cp "$REPO_ROOT/defaults/dot_gitconfig.tmpl" "$SB/new/defaults/"
fi

cat >"$SB/old/defaults/dot_gitconfig.tmpl" <<'OLD'
[user]
	name = Fixture
	email = fixture@example.invalid
[credential "https://github.com"]
	helper = !gh auth git-credential
OLD

cat >"$SB/cfg.toml" <<'TOML'
[data]
git_name = "Fixture"
git_email = "fixture@example.invalid"
theme = "macos-Monterey-dark"
TOML

cz() {
  local home="$1" src="$2"
  shift 2
  env -i HOME="$home" PATH="/usr/bin:/bin" "$CHEZMOI_BIN" --config "$SB/cfg.toml" \
    --source "$src" --destination "$home" --cache "$home/.cz-cache" \
    --persistent-state "$home/.cz-state.boltdb" "$@" </dev/null
}

H1="$SB/h1"
mkdir -p "$H1"
cz "$H1" "$SB/old" apply >/dev/null 2>&1

# Simulate `gh auth setup-git` + an enterprise host login mutating ~/.gitconfig.
git config --file "$H1/.gitconfig" --replace-all 'credential.https://github.com.helper' ''
git config --file "$H1/.gitconfig" --add 'credential.https://github.com.helper' '!/opt/homebrew/bin/gh auth git-credential'
git config --file "$H1/.gitconfig" --replace-all 'credential.https://gist.github.com.helper' ''
git config --file "$H1/.gitconfig" --add 'credential.https://gist.github.com.helper' '!/opt/homebrew/bin/gh auth git-credential'
git config --file "$H1/.gitconfig" --replace-all 'credential.https://git.corp.example.helper' ''
git config --file "$H1/.gitconfig" --add 'credential.https://git.corp.example.helper' '!/opt/homebrew/bin/gh auth git-credential'

rc=0
cz "$H1" "$SB/new" apply --no-tty >"$SB/out" 2>&1 || rc=$?

test_start "gitconfig_apply_after_gh_setup_git_is_non_interactive"
assert_equals "0" "$rc" "applying over a gh-edited ~/.gitconfig needs no prompt: $(cat "$SB/out")"

test_start "gitconfig_resets_inherited_helper_for_github_and_gist"
gh_helpers="$(git config --file "$H1/.gitconfig" --get-all 'credential.https://github.com.helper' | paste -sd '|' -)"
gist_helpers="$(git config --file "$H1/.gitconfig" --get-all 'credential.https://gist.github.com.helper' | paste -sd '|' -)"
assert_equals "|!gh auth git-credential" "$gh_helpers" "github.com clears osxkeychain/libsecret before gh"
assert_equals "|!gh auth git-credential" "$gist_helpers" "gist.github.com clears osxkeychain/libsecret before gh"

test_start "gitconfig_keeps_extra_host_credential_blocks"
corp_helpers="$(git config --file "$H1/.gitconfig" --get-all 'credential.https://git.corp.example.helper' | paste -sd '|' -)"
assert_equals "|!/opt/homebrew/bin/gh auth git-credential" "$corp_helpers" "extra enterprise credential host is preserved"

rc2=0
cz "$H1" "$SB/new" apply --no-tty >"$SB/out2" 2>&1 || rc2=$?
test_start "gitconfig_second_apply_is_stable"
corp_count="$(grep -c '^\[credential "https://git\.corp\.example"\]$' "$H1/.gitconfig" || true)"
assert_equals "0|1" "$rc2|$corp_count" "second apply exits 0 without duplicating kept blocks"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
