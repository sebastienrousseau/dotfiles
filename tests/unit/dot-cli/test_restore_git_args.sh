#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# dot doctor restore --git / --diff run against a real sandboxed git repository:
# every flag is parsed before anything runs, so `--git REF --dry-run` is a
# dry run, and a ref that looks like an option never reaches git.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t restore-git.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
source "$SCRIPT_DIR/../../framework/throwaway_tree.sh"
throwaway_tree "$WORK/code"
RESTORE_FILE="$WORK/code/plugins/doctor/libexec/restore.sh"
cd "$WORK" || exit 1
mkdir -p "$WORK/home" "$WORK/data" "$WORK/bin"
printf 'mine\n' >"$WORK/home/.zshrc"
REPO="$WORK/home/.dotfiles"

# chezmoi stub: a real apply must never touch this machine from a test.
printf '#!/bin/sh\necho "chezmoi:$*" >>"%s/chezmoi.log"\n[ "$1" != status ] || echo " M .zshrc"\n[ "$1" != source-path ] || echo "$SOURCE"\n' "$WORK" >"$WORK/bin/chezmoi"
chmod +x "$WORK/bin/chezmoi"

fixture_git() { git -C "$REPO" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
mkdir -p "$REPO"
git init -q "$REPO"
printf 'one\n' >"$REPO/file.txt"
fixture_git add file.txt
fixture_git commit -q -m one
printf 'two\n' >"$REPO/file.txt"
fixture_git commit -q -am two

reset_state() { # a local edit on top of HEAD, no backups, no side effects
  rm -rf "$WORK/data/dotfiles" "$WORK/chezmoi.log" "$WORK/pwned"
  printf 'local edit\n' >"$REPO/file.txt"
}

restore() {
  RC=0
  OUT="$(cd "${RUN_CWD:-$WORK}" && env HOME="$WORK/home" XDG_DATA_HOME="$WORK/data" \
    SOURCE="${RUN_SOURCE:-$REPO}" PATH="$WORK/bin:$PATH" \
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
    bash "$RESTORE_FILE" "$@" </dev/null 2>&1)" || RC=$?
}

# stopped_at MESSAGE: it failed with MESSAGE and went no further.
stopped_at() {
  assert_equals "1" "$RC" "it exits 1"
  assert_contains "$1" "$(tail -n 1 <<<"$OUT")" "having said why, and nothing after that"
}

test_start "restore_git_then_dry_run_is_a_dry_run"
reset_state
restore --git HEAD~1 --dry-run
assert_equals "0" "$RC" "--git REF --dry-run exits 0"
assert_equals "local edit" "$(cat "$REPO/file.txt")" "the modified file is left untouched"
assert_false '[[ -d "$WORK/data/dotfiles/backups" ]]' "no backup is taken"
assert_false "grep -q apply '$WORK/chezmoi.log'" "chezmoi apply is not run"
assert_contains "file.txt" "$OUT" "the dry run shows what would change"

test_start "restore_dry_run_then_git_is_a_dry_run"
reset_state
restore --dry-run --git HEAD~1
assert_equals "local edit" "$(cat "$REPO/file.txt")" "the order of the flags does not matter"

for bad in "--output=$WORK/pwned" -p; do
  test_start "restore_git_refuses_option_like_ref_${bad%%=*}"
  reset_state
  restore --git "$bad" --dry-run
  assert_not_equals "0" "$RC" "--git $bad is refused"
  assert_false '[[ -e "$WORK/pwned" ]]' "and creates nothing"
  reset_state
  restore --git "$bad"
  assert_not_equals "0" "$RC" "--git $bad without --dry-run is refused"
  assert_false '[[ -e "$WORK/pwned" ]]' "and creates nothing"
  assert_equals "local edit" "$(cat "$REPO/file.txt")" "and restores nothing"
  assert_false '[[ -d "$WORK/data/dotfiles/backups" ]]' "and takes no backup"
  stopped_at "Invalid git ref: '$bad'"
  reset_state
  restore --diff "$bad"
  assert_not_equals "0" "$RC" "--diff $bad is refused"
  assert_false '[[ -e "$WORK/pwned" ]]' "and creates nothing"
done

test_start "restore_git_refuses_unknown_ref"
reset_state
restore --git no-such-ref --dry-run
stopped_at "Unknown git ref: no-such-ref"
restore --git no-such-ref
assert_not_equals "0" "$RC" "an unknown ref is refused without --dry-run"
assert_false '[[ -d "$WORK/data/dotfiles/backups" ]]' "and takes no backup"
assert_equals "local edit" "$(cat "$REPO/file.txt")" "and restores nothing"

# When chezmoi names no source, nothing stands in for one: not the current
# directory and not $DOTFILES_DIR, even when they are git checkouts.
test_start "restore_without_repository_ignores_cwd_repo"
reset_state
RUN_CWD="$REPO" DOTFILES_DIR="$REPO" RUN_SOURCE="$WORK/no-repo" restore --git HEAD~1
stopped_at "chezmoi names no dotfiles source here, so there is nothing to go back in. See: chezmoi source-path"
assert_equals "local edit" "$(cat "$REPO/file.txt")" "and leaves the cwd checkout alone"
assert_false '[[ -d "$WORK/data/dotfiles/backups" ]]' "and takes no backup"
RUN_CWD="$REPO" DOTFILES_DIR="$REPO" RUN_SOURCE="$WORK/no-repo" restore --diff HEAD~1
assert_not_equals "0" "$RC" "--diff with no repository fails"
assert_false '[[ "$OUT" == *"local edit"* ]]' "and diffs nothing"

test_start "restore_git_requires_a_ref"
reset_state
restore --git
assert_not_equals "0" "$RC" "--git without a ref is refused"
restore --diff
assert_not_equals "0" "$RC" "--diff without a ref is refused"

test_start "restore_diff_shows_ref_diff"
reset_state
restore --diff HEAD~1
assert_equals "0" "$RC" "--diff REF exits 0"
assert_contains "+local edit" "$OUT" "and prints the diff"

test_start "restore_git_keeps_uncommitted_work"
reset_state
restore --git HEAD~1
assert_equals "one" "$(cat "$REPO/file.txt")" "the file is restored"
command="$(sed -n 's/.*get them back: git -C [^ ]* //p' <<<"$OUT")"
# The whole hash: of a short one with digits only, git makes the stash's number.
assert_equals "stash apply $(fixture_git rev-parse 'stash@{0}')" "$command" "it names the command that brings the edit back"
fixture_git checkout -q -f HEAD -- .
fixture_git ${command:-status} >/dev/null 2>&1
assert_equals "local edit" "$(cat "$REPO/file.txt")" "and that command does"

test_start "restore_git_replaces_no_untracked_file"
fixture_git rm -q --cached file.txt
fixture_git commit -q -m "stop tracking"
printf 'only copy\n' >"$REPO/file.txt"
restore --git HEAD~1
assert_equals "1" "$RC" "it is refused"
assert_contains "file.txt is not in git here" "$OUT" "with the name of the file"
assert_equals "only copy" "$(cat "$REPO/file.txt")" "which is as it was"
fixture_git reset -q HEAD~1
fixture_git checkout -q -f HEAD -- .

# git replaces what is in the way of a file, a whole folder too, and says
# nothing. Each file here is only on this disk. The ref has file.txt and sub/x.
mkdir -p "$REPO/sub" && echo x >"$REPO/sub/x" && fixture_git add sub && fixture_git commit -q -m sub
fixture_git rm -q -r sub file.txt && fixture_git commit -q -m "without them"
only_here() { # only_here WHAT PATH
  restore --git HEAD~1
  assert_equals "1 mine" "$RC $(cat "$REPO/$2" 2>&1)" "$1 stays"
  assert_contains "Nothing was restored: " "$OUT" "and it says so"
}
test_start "restore_git_replaces_nothing_that_is_only_here"
mkdir "$REPO/file.txt" && echo mine >"$REPO/file.txt/note"
only_here "a file in a folder where the ref has a file" file.txt/note
rm -rf "${REPO:?}/file.txt"
echo mine >"$REPO/sub"
only_here "a file where the ref has a folder" sub
rm -f "${REPO:?}/sub"
git init -q "$REPO/sub" && echo mine >"$REPO/sub/x"
only_here "a repository of its own in there" sub/x
rm -rf "${REPO:?}/sub"
echo now >"$REPO/file.txt" && fixture_git add file.txt && fixture_git commit -q -m again
for mark in assume-unchanged skip-worktree; do
  fixture_git update-index "--$mark" file.txt
  echo mine >"$REPO/file.txt"
  fixture_git branch -f three HEAD~2
  restore --git three
  assert_equals "1 mine" "$RC $(cat "$REPO/file.txt")" "an edit git was told not to look at stays: $mark"
  echo now >"$REPO/file.txt"
  restore --git three --dry-run
  fixture_git update-index "--no-$mark" file.txt
done
cp "$REPO/.git/index" "$WORK/index" && echo broken >"$REPO/.git/index"
restore --git three
assert_equals "1 now" "$RC $(cat "$REPO/file.txt")" "a git that cannot answer restores nothing"
assert_contains "git could not say" "$OUT" "and it says so"
cp "$WORK/index" "$REPO/.git/index"
fixture_git reset -q --hard HEAD~3

test_start "restore_git_restores_the_ref"
reset_state
restore --git HEAD~1
assert_equals "0" "$RC" "--git REF exits 0"
assert_equals "one" "$(cat "$REPO/file.txt")" "the file is restored from the ref"
assert_equals "mine" "$(cat "$WORK"/data/dotfiles/backups/backup_*_pre_restore/.zshrc)" \
  "the file the apply changes is saved as it was before it"
assert_contains "Backup created: " "$OUT" "the way back is named"
assert_contains "chezmoi:apply" "$(cat "$WORK/chezmoi.log" 2>/dev/null)" "and chezmoi is re-applied"

test_start "restore_lists_the_commits_without_a_pager"
source "$SCRIPT_DIR/../../framework/terminal.sh"
# at_a_terminal ARGS...: restore there, with a pager that shows it ran.
at_a_terminal() {
  OUT="$(at_terminal "" env HOME="$WORK/home" XDG_DATA_HOME="$WORK/data" SOURCE="$REPO" PATH="$WORK/bin:$PATH" \
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 TERM=xterm GIT_PAGER="sh -c 'echo PAGED; cat'" bash "$RESTORE_FILE" "$@")"
}
reset_state
mkdir -p "$WORK/data/dotfiles/backups"
at_a_terminal --list
assert_contains " two" "$OUT" "--list shows the history"
assert_not_contains "PAGED" "$OUT" "without a pager"
at_a_terminal --git HEAD~1 --dry-run
assert_contains "1 file changed" "$OUT" "a dry run shows what would change"
assert_not_contains "PAGED" "$OUT" "without a pager"
mkdir -p "$WORK/empty" && git init -q "$WORK/empty"
RUN_SOURCE="$WORK/empty" restore --list
assert_equals "0" "$RC" "a repository without a commit is no error"
assert_contains "(no commits yet)" "$OUT" "and is said to have none"

echo ""
test_start "restore_left_its_own_checkout_alone"
assert_true throwaway_untouched "the copy it ran from is as it was"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
