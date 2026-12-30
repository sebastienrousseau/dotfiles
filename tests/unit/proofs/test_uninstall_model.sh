#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2317,SC2329
# proofs/Dotfiles/Uninstall.lean says which checkouts and commands uninstalling
# deletes. Here scripts/uninstall.sh decides it, for real repositories with the
# work of a user in them, signed by real keys, in a throwaway folder.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/signed_tree.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-uninstall.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid \
  GIT_AUTHOR_DATE='1700000000 +0000' GIT_COMMITTER_DATE='1700000000 +0000' # the same commit has the same id
unset GIT_DIR GIT_WORK_TREE XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
mkdir -p "$HOME/.local/bin" "$WORK/bin"
make_ssh_key "$WORK/maintainer"
make_ssh_key "$WORK/stranger"
signed_tree "$WORK/tree" "$WORK/maintainer"
PATH="$WORK/bin:$PATH"

# What chezmoi noted of a file is in $WORK/noted.
cat >"$WORK/bin/chezmoi" <<'STUB'
#!/usr/bin/env bash
[[ "$1 $2" != "state get" ]] || cat "${0%/bin/*}/noted" 2>/dev/null
STUB
chmod +x "${WORK:?}/bin/chezmoi"

# In a shell of its own, with errexit, as the command runs it.
in_uninstall() {
  "${BASH:-bash}" -c 'set -euo pipefail; source "$1"; shift; "$@"' _ "$WORK/tree/scripts/uninstall.sh" "$@"
}

# ── the two clones ────────────────────────────────────────────────────────
DIR="$WORK/checkout"
checkout_git() { git -C "$DIR" "$@"; }
sign_with "$WORK/maintainer"
git init -q -b main "$DIR"
printf 'secret/\n.env\n.DS_Store\n' >"$DIR/.gitignore"
echo one >"$DIR/file"
echo two >"$DIR/other"
checkout_git add -A
checkout_git commit -q -m one
checkout_git remote add origin "$WORK/nowhere"
cp -R "$DIR" "$WORK/release"
checkout_git update-ref refs/remotes/origin/main HEAD
mv "$DIR" "$WORK/branch"
DIR="$WORK/release"
checkout_git "${SIGN_WITH[@]}" tag -s -m v0.1.0 v0.1.0
checkout_git checkout -q --detach v0.1.0
checkout_git update-ref -d refs/heads/main

# ── and a clone with a submodule that has one itself ──────────────────────
file_git() { git -c protocol.file.allow=always "$@"; }
for r in deep sub top; do
  cp -R "$WORK/branch" "$WORK/make-$r"
  DIR="$WORK/make-$r"
  [[ "$r" != sub ]] || file_git -C "$DIR" submodule --quiet add "$WORK/deep.git" libs/deep
  [[ "$r" != top ]] || file_git -C "$DIR" submodule --quiet add "$WORK/sub.git" sub
  checkout_git commit -q --allow-empty -m "$r"
  git clone -q --bare "$DIR" "$WORK/$r.git"
done
file_git clone -q --recursive "$WORK/top.git" "$WORK/submodule" 2>/dev/null
file_git clone -q "$WORK/top.git" "$WORK/not-cloned"

# new_commit: a commit on top of HEAD that nothing holds yet, in $NEW.
new_commit() { NEW="$(checkout_git commit-tree -p HEAD -m mine 'HEAD^{tree}')"; }
own_tag() { # own_tag KEY|- NAME NAME-IN-TAG
  new_commit
  if [[ "$1" == - ]]; then checkout_git tag -a -m "$3" "$3" "$NEW"; else
    sign_with "$WORK/$1"
    checkout_git "${SIGN_WITH[@]}" tag -s -m "$3" "$3" "$NEW"
  fi
  [[ "$2" == "$3" ]] || { checkout_git update-ref "refs/tags/$2" "refs/tags/$3" && checkout_git update-ref -d "refs/tags/$3"; }
}
add_commits() {
  case "$1" in
    commit-on-a-branch) new_commit && checkout_git update-ref refs/heads/side "$NEW" ;;
    commit-on-head) checkout_git commit -q --allow-empty -m mine ;;
    own-release-tag) own_tag - v9.9.0 v9.9.0 ;;
    strangers-release-tag) own_tag stranger v9.9.0 v9.9.0 ;;
    release-by-another-name) own_tag maintainer v9.9.0 v0.0.1 ;;
    own-tag) own_tag - mine mine ;;
    next-release) own_tag maintainer v0.2.0 v0.2.0 ;;
    tag-on-remote) checkout_git tag v9.8.0 ;;
    in-the-reflog) checkout_git commit -q --allow-empty -m mine && checkout_git reset -q --soft HEAD~1 && checkout_git update-ref -d ORIG_HEAD ;;
    stash) echo later >"$DIR/file" && checkout_git stash push -q -m later ;;
  esac
}
add_files() {
  case "$1" in
    changed) echo mine >"$DIR/file" ;;
    staged) echo mine >"$DIR/file" && checkout_git add file ;;
    deleted) rm "${DIR:?}/file" ;;
    new) echo mine >"$DIR/with space" ;;
    ignored) mkdir "$DIR/secret" && echo mine >"$DIR/secret/note" ;;
    env) echo mine >"$DIR/.env" ;;
    leftover) echo x >"$DIR/.DS_Store" ;;
    assume-unchanged) checkout_git update-index --assume-unchanged file && echo mine >"$DIR/file" ;;
    skip-worktree) checkout_git update-index --skip-worktree file && echo mine >"$DIR/file" ;;
  esac
}
add_other() {
  local linked="$WORK/linked" own
  case "$1" in
    worktree) checkout_git worktree add -q --detach "$linked" ;;
    worktree-by-relative-path)
      checkout_git worktree add -q --detach "$linked"
      own="$(checkout_git rev-parse --absolute-git-dir)/worktrees/linked"
      printf '%s\n' "$(sed 's|/[^/]*|/..|g' <<<"$own")$linked/.git" | cut -c2- >"$own/gitdir"
      ;;
    worktree-gone) checkout_git worktree add -q --detach "$linked" && rm -rf "${linked:?}" ;;
    unreadable) own="$(checkout_git rev-parse --absolute-git-dir)" && rm "${own:?}/HEAD" ;;
  esac
}

# reasons: what was found, in one word each; "sub:" and "deep:" are of those.
reasons() {
  awk '/^  in the repository / { sub(/:$/, ""); n = split($0, part, "/"); at = part[n]; sub(/.* /, "", at); at = at ":"; next }
    { if (at != "" && !sub(/^  /, "")) at = ""; print at $0 }' | sed -n -e 's/^\([a-z:]*\)  it is not a git checkout.*/\1no-git/p' -e 's/^\([a-z:]*\)  git could not.*/\1no-answer/p' \
    -e 's/^\([a-z:]*\)  changed or new files.*/\1files/p' -e 's/^\([a-z:]*\)  ignored files.*/\1ignored/p' \
    -e 's/^\([a-z:]*\)  files git was told not to compare.*/\1unwatched/p' -e 's/^\([a-z:]*\)  commits that are on no remote.*/\1commits/p' \
    -e "s/^\([a-z:]*\)  older commits that only git's reflog.*/\1reflog/p" -e 's/^\([a-z:]*\)  stashes.*/\1stashes/p' \
    -e 's/^\([a-z:]*\)  a worktree.*/\1worktree/p' | uniq | paste -sd' ' -
}

folder_row() {
  local thing found gone=yes
  DIR="$WORK/checkout"
  rm -rf "${DIR:?}" "${WORK:?}/linked" "${WORK:?}/target"
  case "$1" in
    link) mkdir "$WORK/target" && echo mine >"$WORK/target/file" && ln -s "$WORK/target" "$DIR" ;;
    empty) mkdir "$DIR" ;;
    no-git) mkdir "$DIR" && echo mine >"$DIR/file" ;;
    branch | release | submodule | not-cloned) cp -R "$WORK/$1" "$DIR" ;;
    nested | switched-off) cp -R "$WORK/submodule" "$DIR" ;;
  esac
  case "$1" in
    submodule | switched-off) DIR="$WORK/checkout/sub" ;;
    nested) DIR="$WORK/checkout/sub/libs/deep" ;;
  esac
  for thing in $2; do
    add_commits "$thing"
    add_files "$thing"
    add_other "$thing"
  done >/dev/null 2>&1
  DIR="$WORK/checkout"
  [[ "$1" != switched-off ]] || checkout_git submodule --quiet deinit -f sub 2>/dev/null || rm -rf "${DIR:?}/sub/"*
  found="$(in_uninstall local_work "$DIR")"
  in_uninstall remove_source "$DIR" "$found" >/dev/null
  [[ ! -e "$DIR" && ! -L "$DIR" ]] || gone=no
  [[ "$1" != link || -f "$WORK/target/file" ]] || gone="yes, with what it named"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$(reasons <<<"$found")" "$gone"
}
test_start "a_checkout_goes_when_the_model_says"
proof_replay uninstall folder_row

sha() { in_uninstall sha256_of "$1"; }
command_row() {
  local file="$HOME/.local/bin/tour" gone=no
  rm -f "${file:?}" "${WORK:?}/noted"
  for n in 1 2; do echo "$n" >"$WORK/content-$n"; done
  [[ "$1" == - ]] ||
    printf '{"type":"file","mode":493,"contentsSHA256":"%s"}' "$(sha "$WORK/content-$1")" >"$WORK/noted"
  case "$2" in
    link) ln -s "$WORK/content-1" "$file" ;;
    file:*) cp "$WORK/content-${2#file:}" "$file" ;;
  esac
  ! in_uninstall is_as_applied "$file" || gone=yes
  printf '%s\t%s\t%s\n' "$1" "$2" "$gone"
}
test_start "a_command_goes_when_the_model_says"
proof_replay uninstall-commands command_row

print_summary
