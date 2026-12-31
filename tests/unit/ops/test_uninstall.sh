#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# scripts/uninstall.sh, run against a throwaway HOME. The script deletes
# whatever it finds under $HOME, so every run is guarded: HOME must be a
# fresh mktemp directory that is not the real home (on 2026-09-24 an
# uninstall run outside a sandbox purged the real ~/.dotfiles).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/signed_tree.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"

UNINSTALL_SCRIPT="$REPO_ROOT/scripts/uninstall.sh"
REAL_HOME="$HOME"
WORK="$(mktemp -d -t dot-uninstall.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

MANAGED=(
  .dotfiles/README.md .config/chezmoi/chezmoi.toml .config/chezmoi/chezmoistate.boltdb
  .local/share/chezmoi/README.md .cache/chezmoi/x
  .local/bin/dot .local/bin/dot-ai .local/bin/dot-theme-sync .local/bin/tour
  .local/bin/ai_core .local/bin/ai-update .local/bin/antigravity
  .local/bin/git-ai-commit .local/bin/git-ai-diff
  .cache/dotfiles/x .cache/zsh/x .cache/bash/x
  .local/state/dotfiles/x .local/state/dot/cli/x .local/share/dotfiles.log
  .local/share/zsh/completions/_dot .local/share/bash-completion/completions/dot
  .config/fish/completions/dot.fish .local/share/dot/completions/dot.ps1
  .local/share/man/man1/dot.1 .local/share/man/man1/dot-doctor.1dot
  .zshrc.zwc .config/zsh/.zshrc.zwc .config/zsh/rc.d/10-env.zsh.zwc .config/shell/aliases.sh.zwc
)
# nushell's completions.nu stays: config.nu sources it, and nushell does not
# start when a sourced file is missing. dot-other.1 is someone else's page.
KEPT=(.config/keep/me.conf .local/bin/not-ours .cache/other/x
  .config/nushell/completions.nu .local/share/man/man1/dot-other.1)

# uninstall <home> <answer> [args…] — run the script with HOME=<home>, a
# recording chezmoi stub first on PATH, and <answer> typed at its prompt on a
# terminal; without an answer there is no terminal. Refuses (exit 97) unless <home> is inside this test's mktemp dir.
uninstall() {
  local home="$1" answer="$2"
  local -a ask=(at_terminal "$answer")
  [[ -n "$answer" ]] || ask=()
  shift 2
  case "$(cd "$home" && pwd -P)/" in
    "$(cd "$WORK" && pwd -P)"/*) ;;
    *)
      echo "refusing: $home is not inside the test sandbox" >&2
      exit 97
      ;;
  esac
  [[ "$(cd "$home" && pwd -P)" != "$(cd "$REAL_HOME" && pwd -P)" ]] || exit 97
  RC=0
  # The environment is emptied, except the coverage run's tracer (BASH_ENV,
  # PS4, COV_TRACE_FILE, COV_ROOT) when there is one.
  OUT="$(${ask[@]+"${ask[@]}"} env -i ${BASH_ENV:+BASH_ENV="$BASH_ENV"} ${PS4:+PS4="$PS4"} ${COV_TRACE_FILE:+COV_TRACE_FILE="$COV_TRACE_FILE"} ${COV_ROOT:+COV_ROOT="$COV_ROOT"} \
    PATH="$WORK/bin:/usr/bin:/bin" HOME="$home" DOTFILES_ACCESSIBILITY=1 \
    XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
    XDG_CACHE_HOME="$home/.cache" XDG_STATE_HOME="$home/.local/state" \
    bash "$UNINSTALL_SCRIPT" "$@" 2>&1 </dev/null)" || RC=$?
}

# fresh_home <name> — a HOME holding every managed path and some that are not.
fresh_home() {
  local home="$WORK/$1" f
  for f in "${MANAGED[@]}" "${KEPT[@]}"; do
    mkdir -p "$home/$(dirname "$f")"
    printf 'planted\n' >"$home/$f"
  done
  checkout "$home/.dotfiles"
  checkout "$home/.local/share/chezmoi"
  # A generated domain page carries the project's version stamp.
  printf '.TH DOT-DOCTOR 1 "2026-12-02" "dotfiles v0.2.562" "User Commands"\n' \
    >"$home/.local/share/man/man1/dot-doctor.1dot"
  printf '%s\n' "$home"
}

# checkout <dir> — make <dir> a git checkout with all it holds committed and
# at its remote, as install.sh leaves it.
checkout() {
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" add -A
  save_work "$1" "from the remote"
  git -C "$1" update-ref refs/remotes/origin/main HEAD
}

# save_work <dir> <subject> — a commit in <dir> that is on no remote.
save_work() {
  git -C "$1" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null commit -q --allow-empty -m "$2"
}

# The chezmoi stub records its calls; `source-path` prints STUB_SOURCE, and
# `state get` says of every command that it wrote "planted" there.
mkdir -p "$WORK/bin"
{
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/chezmoi.calls"\n' "$WORK"
  cat <<'STUB'
[[ "$1" != source-path ]] || cat "${0%/*}/source" 2>/dev/null
[[ "$1 $2" != "state get" ]] || cat "${0%/*}/state" 2>/dev/null
exit 0
STUB
} >"$WORK/bin/chezmoi"
chmod +x "$WORK/bin/chezmoi"
planted="$(printf 'planted\n' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
printf '{"type":"file","mode":493,"contentsSHA256":"%s"}' "$planted" >"$WORK/bin/state"

test_start "declining_the_prompt_removes_nothing"
H="$(fresh_home declined)"
uninstall "$H" n
assert_equals "0" "$RC" "declining exits 0"
assert_contains "nothing was changed" "$OUT" "and says so"
left=0
for f in "${MANAGED[@]}"; do [[ -e "$H/$f" ]] && left=$((left + 1)); done
assert_equals "${#MANAGED[@]}" "$left" "every managed path is still there"
assert_file_not_exists "$WORK/chezmoi.calls" "chezmoi was never called"

test_start "nobody_to_ask_removes_nothing_and_fails"
H="$(fresh_home unasked)"
uninstall "$H" ""
assert_equals "1" "$RC" "a script can tell that it did not happen"
assert_contains "add --force" "$OUT" "and is told how"
assert_file_exists "$H/.dotfiles/README.md" "the checkout is still there"

test_start "yes_at_the_prompt_uninstalls"
H="$(fresh_home accepted)"
uninstall "$H" y
assert_equals "0" "$RC" "answering y exits 0"
assert_contains "Uninstall complete." "$OUT" "and completes"
assert_file_not_exists "$H/.dotfiles" "the source checkout is removed"

test_start "force_removes_every_managed_path_and_nothing_else"
H="$(fresh_home forced)"
rm -f "$WORK/chezmoi.calls"
uninstall "$H" "" --force
assert_equals "0" "$RC" "--force exits 0 without asking"
assert_equals "0" "$(grep -c 'Continue?' <<<"$OUT")" "no prompt with --force"
assert_equals "source-path state get" "$(cut -d' ' -f1,2 "$WORK/chezmoi.calls" 2>/dev/null | uniq | paste -sd' ' -)" \
  "chezmoi is only asked for its source and what it wrote (no purge)"
left=""
for f in "${MANAGED[@]}"; do [[ -e "$H/$f" ]] && left="$left $f"; done
assert_equals "" "$left" "every managed path is removed"
kept=0
for f in "${KEPT[@]}"; do [[ -f "$H/$f" ]] && kept=$((kept + 1)); done
assert_equals "${#KEPT[@]}" "$kept" "files dotfiles does not own are kept"

# The age identity is the only copy of the key the secrets were encrypted
# to: uninstall keeps it, whatever its name, and says where it is.
test_start "the_age_key_is_kept"
H="$(fresh_home keyed)"
printf 'AGE-SECRET-KEY-1PLANTED\n' >"$H/.config/chezmoi/key.txt"
mkdir -p "$H/.config/chezmoi/keys"
printf '# created: today\nAGE-SECRET-KEY-1SECOND\n' >"$H/.config/chezmoi/keys/old-identity"
uninstall "$H" "" --force
assert_equals "0" "$RC" "uninstall exits 0"
assert_file_exists "$H/.config/chezmoi/key.txt" "key.txt stays"
assert_file_exists "$H/.config/chezmoi/keys/old-identity" "and so does an identity under another name"
assert_file_not_exists "$H/.config/chezmoi/chezmoi.toml" "the rest of the config goes"
assert_file_not_exists "$H/.config/chezmoi/chezmoistate.boltdb" "state included"
assert_contains "Kept your age key: $H/.config/chezmoi/key.txt" "$OUT" "the kept key is named"

test_start "without_a_key_the_config_directory_goes"
H="$(fresh_home keyless)"
mkdir -p "$H/.config/chezmoi/empty/nested"
uninstall "$H" "" --force
assert_dir_not_exists "$H/.config/chezmoi" "nothing of chezmoi's config is left"
assert_equals "0" "$(grep -c 'Kept your age key' <<<"$OUT")" "and no key is mentioned"

test_start "a_source_elsewhere_is_named_not_deleted"
H="$(fresh_home elsewhere)"
mkdir -p "$H/src/mine"
printf '%s\n' "$H/src/mine" >"$WORK/bin/source"
uninstall "$H" "" --force
rm -f "$WORK/bin/source"
assert_dir_exists "$H/src/mine" "a source outside ~/.dotfiles stays"
assert_contains "Left in place: $H/src/mine" "$OUT" "and is named"

test_start "the_removed_checkout_is_not_named"
H="$(fresh_home inside)"
printf '%s\n' "$H/.dotfiles/defaults" >"$WORK/bin/source"
uninstall "$H" "" --force
rm -f "$WORK/bin/source"
assert_equals "0" "$(grep -c 'Left in place' <<<"$OUT")" "the source was ~/.dotfiles, which is gone: nothing to name"

# Work that may exist nowhere else is never deleted, with or without --force:
# the folder stays, what was found is named, and so is the way to delete it.
# keeps <name> <folder> <what is named> — uninstall the home $H.
keeps() {
  test_start "$1"
  uninstall "$H" "" --force
  assert_equals "0" "$RC" "uninstall exits 0"
  assert_dir_exists "$H/$2" "$2 stays"
  assert_contains "Kept $H/$2" "$OUT" "and is named as kept"
  assert_contains "$3" "$OUT" "with what was found"
  assert_contains "rm -rf -- $H/$2" "$OUT" "and how to delete it by hand"
  assert_file_not_exists "$H/.local/bin/dot" "the rest is removed"
}

for source in .dotfiles .local/share/chezmoi; do
  H="$(fresh_home "commit-${source##*/}")"
  save_work "$H/$source" "never pushed"
  keeps "an_unpushed_commit_keeps_$source" "$source" "never pushed"

  H="$(fresh_home "edit-${source##*/}")"
  echo mine >>"$H/$source/README.md"
  keeps "an_edited_file_keeps_$source" "$source" "README.md"

  H="$(fresh_home "nogit-${source##*/}")"
  mv "${H:?}/${source:?}/.git" "${WORK:?}/git-${source##*/}"
  keeps "a_folder_without_git_keeps_$source" "$source" "not a git checkout"
done

H="$(fresh_home new-file)"
echo mine >"$H/.dotfiles/notes.txt"
git -C "$H/.dotfiles" config status.showUntrackedFiles no
keeps "a_new_file_counts_even_when_git_status_hides_it" .dotfiles "notes.txt"

H="$(fresh_home branch)"
git -C "$H/.dotfiles" checkout -q -b side
save_work "$H/.dotfiles" "on another branch"
git -C "$H/.dotfiles" checkout -q -
keeps "a_commit_on_another_branch_counts" .dotfiles "on another branch"

H="$(fresh_home stash)"
echo later >>"$H/.dotfiles/README.md"
git -C "$H/.dotfiles" -c user.name=t -c user.email=t@example.invalid stash push -q -m "for later"
keeps "a_stash_counts" .dotfiles "for later"

H="$(fresh_home env)"
printf '.env\n' >"$H/.dotfiles/.git/info/exclude"
echo TOKEN=planted >"$H/.dotfiles/.env"
keeps "an_ignored_env_file_counts" .dotfiles ".env"
assert_equals "0" "$(grep -c planted <<<"$OUT")" "its content is not printed"

H="$(fresh_home worktree)"
git -C "$H/.dotfiles" worktree add -q --detach "$WORK/linked"
keeps "a_worktree_that_uses_it_counts" .dotfiles "$WORK/linked"

H="$(fresh_home relative)"
git -C "$H/.dotfiles" worktree add -q --detach "$WORK/relative-tree"
echo "../../../../../relative-tree/.git" >"$H/.dotfiles/.git/worktrees/relative-tree/gitdir"
keeps "a_worktree_named_by_a_relative_path_counts" .dotfiles "relative-tree"

# A submodule, and a commit in it that only a branch holds: git status of the
# checkout around it says nothing.
with_submodule() { # with_submodule <home name>
  H="$(fresh_home "$1")"
  [[ -d "$WORK/lib.git" ]] || {
    git init -q -b main "$WORK/lib"
    save_work "$WORK/lib" "the library"
    git clone -q --bare "$WORK/lib" "$WORK/lib.git"
  }
  git -C "$H/.dotfiles" -c protocol.file.allow=always submodule --quiet add "$WORK/lib.git" lib
  save_work "$H/.dotfiles" "use the library"
  git -C "$H/.dotfiles" update-ref refs/remotes/origin/main HEAD
  git -C "$H/.dotfiles/lib" checkout -q -b mine
  save_work "$H/.dotfiles/lib" "a fix in the library"
  git -C "$H/.dotfiles/lib" checkout -q main
}
with_submodule submodule
assert_equals "" "$(git -C "$H/.dotfiles" status --porcelain)" "git status is silent"
keeps "a_commit_in_a_submodule_counts" .dotfiles "a fix in the library"
assert_contains "in the repository lib:" "$OUT" "and says where it is"
with_submodule switched-off
git -C "$H/.dotfiles" submodule --quiet deinit -f lib
assert_equals "" "$(ls -A "$H/.dotfiles/lib")" "its folder is empty"
keeps "a_commit_in_a_submodule_that_is_switched_off_counts" .dotfiles "a fix in the library"
with_submodule clean-submodule
git -C "$H/.dotfiles/lib" branch -q -D mine
rm -rf "${H:?}/.dotfiles/.git/modules/lib/logs"
test_start "a_submodule_that_is_at_its_remote_does_not_count"
uninstall "$H" "" --force
assert_false "[[ -e '$H/.dotfiles' ]]" "the checkout goes: $(grep -A9 Kept <<<"$OUT")"

# git walks up to the next repository when this one is broken.
H="$(fresh_home above)"
rm "${H:?}/.dotfiles/.git/HEAD"
git init -q "$H"
git -C "$H" add -f .dotfiles/README.md
echo '*' >"$H/.git/info/exclude"
rm -rf "${H:?}/.git/logs"
keeps "a_repository_above_does_not_answer_for_a_broken_one" .dotfiles "git could not check for changed or new files"

if [[ "$(id -u)" != 0 ]]; then
  H="$(fresh_home closed-folder)"
  mkdir -p "$H/.dotfiles/.git/modules/closed"
  chmod 000 "$H/.dotfiles/.git/modules/closed"
  keeps "a_folder_that_cannot_be_read_counts" .dotfiles "not every folder in it could be read"
  chmod 700 "$H/.dotfiles/.git/modules/closed"
fi

# only_a_tag <name>: an unpushed commit that nothing but the tag <name> holds.
only_a_tag() {
  git -C "$H/.dotfiles" checkout -q --detach
  save_work "$H/.dotfiles" "tagged and never pushed"
  git -C "$H/.dotfiles" tag "$1"
  git -C "$H/.dotfiles" checkout -q -
}
for tag in v9.9 v9.9.9 wip; do
  H="$(fresh_home "tag-$tag")"
  only_a_tag "$tag"
  rm -rf "${H:?}/.dotfiles/.git/logs"
  keeps "a_commit_that_only_the_tag_${tag}_holds_counts" .dotfiles "tagged and never pushed"
done
H="$(fresh_home tag-and-branch)"
save_work "$H/.dotfiles" "tagged and never pushed"
git -C "$H/.dotfiles" tag v9.9
keeps "a_tag_of_your_own_does_not_hide_a_commit" .dotfiles "tagged and never pushed"

H="$(fresh_home reflog)"
git -C "$H/.dotfiles" checkout -q --detach
save_work "$H/.dotfiles" "left behind"
git -C "$H/.dotfiles" checkout -q -
keeps "a_commit_that_only_the_reflog_holds_counts" .dotfiles "left behind"

H="$(fresh_home ignored)"
printf 'private/\n' >"$H/.dotfiles/.git/info/exclude"
mkdir "$H/.dotfiles/private" && echo mine >"$H/.dotfiles/private/note"
keeps "an_ignored_file_counts" .dotfiles "private/note"

for how in assume-unchanged skip-worktree; do
  H="$(fresh_home "$how")"
  git -C "$H/.dotfiles" update-index "--$how" README.md
  echo mine >>"$H/.dotfiles/README.md"
  keeps "an_edit_hidden_with_${how}_counts" .dotfiles "README.md"
done

test_start "what_the_system_leaves_does_not_count"
H="$(fresh_home leftovers)"
printf '.DS_Store\n__pycache__/\n' >"$H/.dotfiles/.git/info/exclude"
mkdir -p "$H/.dotfiles/tools/__pycache__" && : >"$H/.dotfiles/tools/__pycache__/x.pyc" && : >"$H/.dotfiles/.DS_Store"
uninstall "$H" "" --force
assert_dir_not_exists "$H/.dotfiles" "ignored files that nobody made by hand"

test_start "a_command_that_is_not_as_dot_wrote_it_stays"
H="$(fresh_home commands)"
echo "my own lines" >>"$H/.local/bin/tour"
rm "${H:?}/.local/bin/ai-update"
ln -s "$H/.config/keep/me.conf" "$H/.local/bin/ai-update"
uninstall "$H" "" --force
assert_file_contains "$H/.local/bin/tour" "my own lines" "an edited command is kept"
assert_equals "$H/.config/keep/me.conf" "$(readlink "$H/.local/bin/ai-update")" "and so is a link in the place of one"
assert_contains "Kept $H/.local/bin/tour" "$OUT" "and it says so"
assert_file_not_exists "$H/.local/bin/dot" "the unchanged ones go"

H="$(fresh_home broken)"
mv "${H:?}/.dotfiles/.git/HEAD" "${WORK:?}/HEAD"
keeps "a_checkout_git_cannot_read_counts" .dotfiles "git could not"

test_start "a_release_checkout_is_removed"
make_ssh_key "$WORK/maintainer"
signed_tree "$WORK/tree" "$WORK/maintainer"
sign_with "$WORK/maintainer"
H="$(fresh_home release)"
git -C "$H/.dotfiles" -c user.name=t -c user.email=t@example.invalid "${SIGN_WITH[@]}" tag -s -m v1.2.3 v1.2.3
git -C "$H/.dotfiles" checkout -q --detach v1.2.3
git -C "$H/.dotfiles" update-ref -d refs/remotes/origin/main
git -C "$H/.dotfiles" for-each-ref --format='%(refname:short)' refs/heads |
  while IFS= read -r b; do git -C "$H/.dotfiles" update-ref -d "refs/heads/$b"; done
cp -R "$H" "$WORK/release-too"
UNINSTALL_SCRIPT="$WORK/tree/scripts/uninstall.sh"
uninstall "$H" "" --force
assert_dir_not_exists "$H/.dotfiles" "a clone of a release, as install.sh makes it, holds nothing of the user's"
H="$WORK/release-too"
rm -rf "${H:?}/.local/share/chezmoi"
mv "${H:?}/.dotfiles" "${H:?}/.local/share/chezmoi"
signed_tree "$H/.dotfiles" "$WORK/maintainer"
checkout "$H/.dotfiles"
UNINSTALL_SCRIPT="$H/.dotfiles/scripts/uninstall.sh"
uninstall "$H" "" --force
assert_equals "0|no|no" "$RC|$([[ -e "$H/.dotfiles" ]] && echo yes || echo no)|$([[ -e "$H/.local/share/chezmoi" ]] && echo yes || echo no)" \
  "also when the checkout that knows the signers goes first"
UNINSTALL_SCRIPT="$REPO_ROOT/scripts/uninstall.sh"

test_start "an_empty_folder_is_removed"
H="$(fresh_home empty)"
mv "${H:?}/.dotfiles" "${WORK:?}/emptied"
mkdir "$H/.dotfiles"
uninstall "$H" "" --force
assert_dir_not_exists "$H/.dotfiles" "an empty folder holds nothing"

test_start "a_link_goes_and_its_target_stays"
H="$(fresh_home linked)"
mv "${H:?}/.dotfiles" "${H:?}/mine"
ln -s "$H/mine" "$H/.dotfiles"
uninstall "$H" "" --force
assert_equals "" "$(readlink "$H/.dotfiles")" "the link is removed"
assert_file_exists "$H/mine/README.md" "the folder it named stays"

test_start "a_kept_source_is_named_once"
H="$(fresh_home once)"
mkdir -p "$H/.dotfiles/defaults"
save_work "$H/.dotfiles" "never pushed"
printf '%s\n' "$H/.dotfiles/defaults" >"$WORK/bin/source"
uninstall "$H" "" --force
: >"$WORK/bin/source"
assert_contains "Kept $H/.dotfiles" "$OUT" "the checkout is kept"
assert_equals "0" "$(grep -c 'Left in place' <<<"$OUT")" "and not named a second time"

test_start "the_real_home_is_untouched"
assert_file_exists "$REPO_ROOT/scripts/uninstall.sh" "the checkout under test is intact"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
