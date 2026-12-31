#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot_source_update: bring a checkout of the dotfiles up to its remote, having
# checked who signed what it takes, before anything of it is checked out or
# applied. docs/security/UPDATE_VERIFICATION.md says what is accepted and why.
#
# The signers are those of the install.sh beside this file, so of the version
# that is installed, never of the one being fetched.
#
# Sourced by plugins/system/libexec/system.sh and scripts/ops/chezmoi-update.sh;
# inherits set -euo pipefail. Bash 3.2 compatible; defines functions only.

_DOT_SOURCE_VERIFY_DIR="$(cd "${BASH_SOURCE[0]%/*}" && pwd)"

# dot_source_is_checkout <path>: succeed when <path> lies in a git checkout, one
# that git cannot read (or no git) included: chezmoi would pull it unchecked
# with a git of its own. .chezmoiroot puts <path> one folder down.
dot_source_is_checkout() {
  [[ -d "$1" ]] || return 1
  git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1 || [[ -e "$1/.git" || -e "$1/../.git" ]]
}

# _dot_source_refuse <reason>: say so, and how to go on regardless.
_dot_source_refuse() {
  printf 'Refused: %s. Nothing was changed or applied. DOTFILES_INSECURE=1 updates without this check. [dot.security.E0004]\n' "$1" >&2
  return 1
}

# _dot_source_origin <dir> <remote>: print "ours" for this project's own
# repository, however it is spelled (https, ssh, an ssh host alias), "other" for
# any other, or nothing when git cannot say. --get-url is what a fetch really
# asks: the first of several URLs, after url.<base>.insteadOf. "other" is not
# checked, so only grep's plain "no match" says it. A pipe would too, now and
# then: grep stops at its match, and what still writes to it then fails.
_dot_source_origin() {
  local urls rc=0
  urls="$(git -C "$1" ls-remote --get-url "$2" 2>/dev/null)" && [[ -n "$urls" ]] || return 0
  urls="$urls"$'\n'"$(git -C "$1" config --get-all "remote.$2.url")" || true
  grep -qiE '(^|[:/])sebastienrousseau/dotfiles(\.git)?/?$' <<<"$urls" || rc=$?
  case "$rc" in
    0) echo ours ;;
    1) echo other ;;
  esac
}

# _dot_maintainer_signed <dir> <tag|commit> <name> [signers]: the installer's
# own check, run from the installed install.sh.
_dot_maintainer_signed() {
  # shellcheck disable=SC2016  # expanded by the inner shell
  "${BASH:-bash}" -c 'source "$1" >/dev/null 2>&1 && shift && signed_by_maintainer "$@"' _ \
    "$_DOT_SOURCE_VERIFY_DIR/../../install.sh" "$@" >/dev/null 2>&1
}

# _dot_github_signed <dir> <commit>: succeed when GitHub's own key signed the
# commit, as it does for every pull request merged on github.com; 2 when that
# cannot be told here (no gpg, or a key we do not have). gpg gets a home of its
# own that holds only that key, so the user's keyring plays no part.
_dot_github_signed() (
  grep -q '^gpgsig.*BEGIN PGP SIGNATURE' <<<"$(git -C "$1" cat-file commit "$2")" || return 1
  command -v gpg >/dev/null 2>&1 || return 2
  GNUPGHOME="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/dot-gpg.XXXXXX")" || return 2
  export GNUPGHOME
  trap 'rm -rf "${GNUPGHOME:?}"' EXIT
  gpg --batch --quiet --no-autostart --import "$_DOT_SOURCE_VERIFY_DIR/github-web-flow.asc" 2>/dev/null || return 2
  status="$(git -C "$1" -c gpg.program=gpg -c gpg.openpgp.program=gpg verify-commit --raw "$2" 2>&1)" && return 0
  case "$status" in *"] NO_PUBKEY "*) return 2 ;; esac
  return 1
)

# _dot_newest_release <dir> <remote>: print the remote's highest vX.Y.Z tag.
_dot_newest_release() {
  git -C "$1" ls-remote --tags --refs --sort=-v:refname "$2" 'v*' |
    awk -F/ '!tag && $3 ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ { tag = $3 } END { print tag }'
}

# _dot_fetch_release <dir> <remote>: fetch the newest release and print its
# tag, and "known" when the tag was here before. A shallow clone, as install.sh
# makes, stays shallow.
_dot_fetch_release() {
  local tag known depth=""
  tag="$(_dot_newest_release "$1" "$2")" && [[ -n "$tag" ]] || {
    printf 'No release could be read from the remote "%s" (offline?); nothing was changed.\n' "$2" >&2
    return 1
  }
  [[ "$(git -C "$1" rev-parse --is-shallow-repository)" != true ]] || depth="--depth=1"
  known="$(git -C "$1" tag --list "$tag")"
  git -C "$1" fetch --quiet ${depth:+"$depth"} "$2" "refs/tags/$tag:refs/tags/$tag" >&2 || return 1
  printf '%s %s\n' "$tag" "${known:+known}"
}

# _dot_drop_refused <dir> <tag> <known>: a refused release goes again unless it
# was here before. Left behind, its tag would keep the right one of that name
# out, and make a checkout at the same commit look like a newer release.
_dot_drop_refused() {
  [[ -n "$3" ]] || git -C "$1" tag -d "$2" >/dev/null 2>&1 || true
  return 1
}

# _dot_accept_other <dir> <commit>: a remote that is not ours, such as the
# user's own fork. We cannot know who signs there, so it is only checked when
# the user says who does: git config dotfiles.allowedSigners <file>. Only git's
# "not set" (1) counts as not asked; a setting it cannot read is no answer.
_dot_accept_other() {
  local signers rc=0
  signers="$(git -C "$1" config --type=path dotfiles.allowedSigners)" || rc=$?
  if [[ "$rc" == 1 ]]; then
    printf 'Note: this checkout follows a remote that is not sebastienrousseau/dotfiles, so signatures are not checked. To require yours: git config dotfiles.allowedSigners <file>\n' >&2
    return 0
  fi
  [[ "$rc" == 0 ]] || _dot_source_refuse "git cannot read the setting dotfiles.allowedSigners" || return 1
  [[ -r "$signers" ]] && _dot_maintainer_signed "$1" commit "$2" "$(cat "$signers")" ||
    _dot_source_refuse "$2 is not signed by a key in $signers (dotfiles.allowedSigners)"
}

# _dot_accept_tag <dir> <tag>: print the release tag when the maintainer signed
# it, or refuse.
_dot_accept_tag() {
  _dot_maintainer_signed "$1" tag "$2" || _dot_source_refuse "release $2 is not signed by a key of KEYS.asc" || return 1
  printf '%s\n' "$2"
}

# _dot_accept_release_of <dir> <remote> <commit>: print the commit of the newest
# release, when the maintainer signed it and it is part of <commit>'s history.
_dot_accept_release_of() {
  local fetched tag known
  fetched="$(_dot_fetch_release "$1" "$2")" || return 1
  read -r tag known <<<"$fetched"
  printf 'The signature on the newest commit cannot be checked here (it needs gpg and a GitHub key this version knows), so the newest signed release, %s, is used.\n' "$tag" >&2
  _dot_accept_tag "$1" "$tag" >/dev/null || _dot_drop_refused "$1" "$tag" "$known" || return 1
  git -C "$1" merge-base --is-ancestor "$tag" "$3" 2>/dev/null ||
    _dot_source_refuse "release $tag is not part of the branch this checkout follows" ||
    _dot_drop_refused "$1" "$tag" "$known" || return 1
  git -C "$1" rev-parse "$tag^{commit}"
}

# _dot_accept_tip <dir> <remote> <commit>: print the commit to move to: <commit>
# itself when the maintainer or GitHub signed it, or, when GitHub's signature
# cannot be checked here, the newest release, which the maintainer signs.
_dot_accept_tip() {
  local rc=0
  if ! _dot_maintainer_signed "$1" commit "$3"; then
    _dot_github_signed "$1" "$3" || rc=$?
  fi
  case "$rc" in
    0) printf '%s\n' "$3" ;;
    2) _dot_accept_release_of "$1" "$2" "$3" ;;
    *) _dot_source_refuse "commit $3 is signed neither by the maintainer (KEYS.asc) nor by GitHub" ;;
  esac
}

# _dot_accept_ours <dir> <remote> <old upstream commit|""> <commit|tag>: the
# same for this project's repository, a release when there is no old commit. An
# older signed commit is still signed, so our branches must only move forward.
_dot_accept_ours() {
  if [[ ! -f "$_DOT_SOURCE_VERIFY_DIR/../../install.sh" ]]; then
    _dot_source_refuse "$(cd "$_DOT_SOURCE_VERIFY_DIR/../.." && pwd)/install.sh, which holds the signer check, is missing" || return 1
  fi
  if [[ -z "$3" ]]; then
    _dot_accept_tag "$1" "$4"
    return
  fi
  git -C "$1" merge-base --is-ancestor "$3" "$4" ||
    _dot_source_refuse "the history of the remote branch was rewritten: $4 does not follow $3" || return 1
  _dot_accept_tip "$1" "$2" "$4"
}

# _dot_accept <dir> <remote> <old upstream commit|""> <commit|tag>: the whole
# decision (proofs/Dotfiles/Source.lean): print what to move to, or refuse.
# Without an old commit the last word is a release tag.
_dot_accept() {
  if [[ "${DOTFILES_INSECURE:-0}" == "1" ]]; then
    printf 'WARNING: DOTFILES_INSECURE=1: %s is taken without checking who signed it.\n' "$4" >&2
    printf '%s\n' "$4"
    return 0
  fi
  case "$(_dot_source_origin "$1" "$2")" in
    ours) _dot_accept_ours "$@" ;;
    other) _dot_accept_other "$1" "$4^{commit}" && printf '%s\n' "$4" ;;
    *) _dot_source_refuse "git cannot say where the remote $2 leads" ;;
  esac
}

# _dot_follow <dir> <upstream ref> <old commit> <new commit> <remote's commit>:
# the remote-tracking branch follows to what was accepted, never back to a
# release older than it. A local branch as upstream is left alone.
_dot_follow() {
  [[ "$2" == refs/remotes/* ]] || return 0
  [[ "$4" == "$5" ]] || git -C "$1" merge-base --is-ancestor "$3" "$4" || return 0
  git -C "$1" update-ref -m "dot: update" "$2" "$4"
}

# _dot_moves <dir> <old upstream commit> <new commit> <remote's commit>: succeed
# when there is something to move to: not already there, and, for a release
# taken in place of the remote's commit, not without a part of the upstream
# that is here now.
_dot_moves() {
  local base
  ! git -C "$1" merge-base --is-ancestor "$3" HEAD || return 1
  [[ "$3" != "$4" ]] || return 0
  base="$(git -C "$1" merge-base "$2" HEAD)" && git -C "$1" merge-base --is-ancestor "$base" "$3"
}

# _dot_update_branch <dir> <branch>: fetch, check, then move as `git pull
# --rebase --autostash` does. The fetch leaves the remote-tracking branch alone
# (--refmap=), so what is refused is not what the next command finds there.
_dot_update_branch() {
  local dir="$1" remote upstream old="" tip target
  remote="$(git -C "$dir" config "branch.$2.remote")" &&
    old="$(git -C "$dir" rev-parse --verify --quiet '@{upstream}^{commit}')" || old=""
  if [[ -z "$old" ]]; then
    printf 'Dotfiles branch %s has no upstream. Push it with -u or explicitly select a tracked branch; no files were changed.\n' "$2" >&2
    return 1
  fi
  git -C "$dir" fetch --quiet --refmap= "$remote" "$(git -C "$dir" config "branch.$2.merge")" >&2 || {
    printf 'The remote "%s" could not be reached (offline?); nothing was changed.\n' "$remote" >&2
    return 1
  }
  tip="$(git -C "$dir" rev-parse --verify 'FETCH_HEAD^{commit}')" || return 1
  target="$(_dot_accept "$dir" "$remote" "$old" "$tip")" || return 1
  upstream="$(git -C "$dir" rev-parse --symbolic-full-name '@{upstream}')"
  _dot_follow "$dir" "$upstream" "$old" "$target" "$tip" || return 1
  _dot_moves "$dir" "$old" "$target" "$tip" || return 0
  git -C "$dir" rebase --quiet --autostash --onto "$target" --fork-point "$upstream" >&2
}

# _dot_update_release <dir>: a checkout at a release tag, as install.sh leaves
# it, moves to the newest release.
_dot_update_release() {
  local dir="$1" fetched tag known here
  here="$(git -C "$dir" describe --tags --exact-match --match 'v[0-9]*' HEAD 2>/dev/null)" || {
    printf 'Dotfiles checkout is detached; switch to a tracked branch before upgrading.\n' >&2
    return 1
  }
  if [[ -n "$(git -C "$dir" status --porcelain)" ]]; then
    printf 'uncommitted changes; commit or stash them, then rerun\n' >&2
    return "${EX_TEMPFAIL:-75}"
  fi
  fetched="$(_dot_fetch_release "$dir" origin)" || return 1
  read -r tag known <<<"$fetched"
  _dot_accept "$dir" origin "" "$tag" >/dev/null || _dot_drop_refused "$dir" "$tag" "$known" || return 1
  [[ "$(printf '%s\n%s\n' "$here" "$tag" | sort -t. -k1.2,1n -k2,2n -k3,3n | tail -n 1)" == "$tag" ]] || return 0
  git -C "$dir" -c advice.detachedHead=false checkout --quiet --detach "refs/tags/$tag" >&2
}

# dot_source_update <dir>: update the checkout <dir> lies in. 0 when it is up
# to date and may be applied; 75 when it is left as it is because of local
# changes; anything else says why nothing was changed.
dot_source_update() {
  local dir branch
  dir="$(git -C "$1" rev-parse --show-toplevel)" || return 1
  if branch="$(git -C "$dir" symbolic-ref --quiet --short HEAD)"; then
    _dot_update_branch "$dir" "$branch" || return $?
  else
    _dot_update_release "$dir" || return $?
  fi
  [[ ! -f "$dir/.gitmodules" ]] || git -C "$dir" submodule --quiet update --recursive >&2
}
