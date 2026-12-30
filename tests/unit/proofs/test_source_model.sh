#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2317,SC2329
# proofs/Dotfiles/Source.lean says which commit or release an update takes.
# Here lib/dot/source-verify.sh takes them, from a small repository whose
# commits differ in who signed them. git and the SSH signatures are real; the
# gpg is a stand-in that says what the signature in the commit says of itself,
# so that the test needs no gpg and is the same everywhere.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/trace_env.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-source.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid \
  GIT_AUTHOR_DATE='1700000000 +0000' GIT_COMMITTER_DATE='1700000000 +0000'
unset DOTFILES_INSECURE GIT_DIR GIT_WORK_TREE
REAL_GIT="$(command -v git)"
mkdir -p "$HOME" "$WORK/bin" "$WORK/deaf" "$WORK/tree/lib" "$WORK/sebastienrousseau" "$WORK/someone"

for key in maintainer stranger; do
  ssh-keygen -q -t ed25519 -N '' -C "$key" -f "$WORK/$key" >/dev/null
done
signers() { printf 't@example.invalid namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$WORK/$1.pub")"; }
signers stranger >"$WORK/signers"

# The installed tree trusts the maintainer key made here.
trace_copy "$REPO_ROOT/lib/dot" "$WORK/tree/lib/dot"
SIGNERS="$(signers maintainer)" awk '
  /^DOTFILES_ALLOWED_SIGNERS=/ { print "DOTFILES_ALLOWED_SIGNERS='\''" ENVIRON["SIGNERS"] "'\''"; skip = 1 }
  !skip { print }
  skip && /'\''$/ { skip = 0 }' "$REPO_ROOT/install.sh" >"$WORK/install.sh"

cat >"$WORK/bin/gpg" <<'STUB'
#!/usr/bin/env bash
signature=""
for arg in "$@"; do [[ "$arg" != *.git* && ! -f "$arg" ]] || signature="$(cat "$arg")"; done
[[ " $* " == *" --verify "* ]] || exit 0
cat >/dev/null
echo '[GNUPG:] NEWSIG' # git looks for the verdict at the start of a later line
id=0123456789ABCDEF finger=0123456789ABCDEF0123456789ABCDEF01234567
case "$signature" in
  *github*) printf '[GNUPG:] GOODSIG %s t\n[GNUPG:] VALIDSIG %s 2026-01-01 1 0 4 0 1 10 00 %s\n[GNUPG:] TRUST_ULTIMATE 0 pgp\n' "$id" "$finger" "$finger" ;;
  *newkey*) printf '[GNUPG:] ERRSIG %s 1 10 00 1 9 -\n[GNUPG:] NO_PUBKEY %s\n' "$id" "$id"; exit 2 ;;
  *) printf '[GNUPG:] BADSIG %s t\n' "$id"; exit 1 ;;
esac
STUB
# A git that cannot say where a remote leads.
printf '#!/usr/bin/env bash\n[[ " $* " != *" --get-url "* ]] || exit 128\nexec %q "$@"\n' "$REAL_GIT" >"$WORK/deaf/git"
chmod +x "${WORK:?}/bin/gpg" "${WORK:?}/deaf/git"
PATH="$WORK/bin:$PATH"

# ── the repository: commit N, or N of a signer, is refs/keep/N[-SIGNER] ───
REMOTE="$WORK/sebastienrousseau/dotfiles.git" CHECKOUT="$WORK/checkout"
git init -q --bare -b main "$REMOTE"
ln -s "$REMOTE" "$WORK/someone/dotfiles.git"
remote_git() { git -C "$REMOTE" "$@"; }
TREE="$(remote_git mktree </dev/null)"
ssh_sign=(-c gpg.format=ssh -c commit.gpgsign=true)
# commit NAME SIGNER PARENT...: make refs/keep/NAME.
commit() {
  local name="$1" who="$2" p new
  local -a parents=()
  shift 2
  for p in "$@"; do parents+=(-p "refs/keep/$p"); done
  case "$who" in
    maintainer | stranger)
      new="$(remote_git "${ssh_sign[@]}" -c user.signingkey="$WORK/$who" commit-tree -S ${parents[@]+"${parents[@]}"} -m "$name" "$TREE")"
      ;;
    *) new="$(remote_git commit-tree ${parents[@]+"${parents[@]}"} -m "$name" "$TREE")" ;;
  esac
  case "$who" in github | newkey | forged)
    new="$(remote_git cat-file commit "$new" | awk -v who="$who" '
      /^$/ && !done { print "gpgsig -----BEGIN PGP SIGNATURE-----\n \n " who "\n -----END PGP SIGNATURE-----"; done = 1 }
      { print }' | remote_git hash-object -t commit -w --stdin)"
    ;;
  esac
  remote_git update-ref "refs/keep/$name" "$new"
  NAMES+="$new=${name%%-*} "
}
NAMES=" "
name_of() {
  local rest="${NAMES#*" $1="}"
  [[ "$rest" == "$NAMES" ]] && echo "$1" || echo "${rest%% *}"
}
commit 1 maintainer
commit 2 maintainer 1
commit 6 maintainer 1
commit 3 maintainer 2 6
commit 7 maintainer
for who in maintainer github newkey unsigned stranger forged; do commit "4-$who" "$who" 3; done
remote_git update-ref refs/keep/4 refs/keep/4-newkey # what a release at 4 is of
# tag NAME COMMIT: refs/keep/NAME-COMMIT-signed and -unsigned.
tag() {
  remote_git tag -a -m "$1" "$1" "refs/keep/$2"
  remote_git update-ref "refs/keep/$1-$2-unsigned" "refs/tags/$1"
  remote_git "${ssh_sign[@]}" -c user.signingkey="$WORK/maintainer" tag -f -s -m "$1" "$1" "refs/keep/$2" >/dev/null
  remote_git update-ref "refs/keep/$1-$2-signed" "refs/tags/$1"
  remote_git update-ref -d "refs/tags/$1"
}
for n in 2 3 4 6 7; do tag v0.1.0 "$n"; done
tag v0.8.0 1
tag v0.9.0 2
tag v0.10.0 3

git init -q -b main "$CHECKOUT"
checkout_git() { git -C "$CHECKOUT" "$@"; }
checkout_git remote add origin "$REMOTE"
checkout_git config branch.main.remote origin
checkout_git config branch.main.merge refs/heads/main
checkout_git fetch -q origin '+refs/keep/*:refs/keep/*'

# facts INSECURE ORIGIN ASKED INSTALLER: make them so.
facts() {
  local url="$REMOTE"
  [[ "$2" != other ]] || url="$WORK/someone/dotfiles.git"
  checkout_git config remote.origin.url "$url"
  checkout_git config --unset dotfiles.allowedSigners
  case "$3" in
    unreadable) checkout_git config dotfiles.allowedSigners '~no-such-user-here/signers' ;;
    stranger) checkout_git config dotfiles.allowedSigners "$WORK/signers" ;;
  esac
  rm -f "${WORK:?}/tree/install.sh"
  [[ "$4" != yes ]] || cp "$WORK/install.sh" "$WORK/tree/install.sh"
  checkout_git tag --list | while IFS= read -r t; do checkout_git update-ref -d "refs/tags/$t"; done
  remote_git tag --list | while IFS= read -r t; do remote_git update-ref -d "refs/tags/$t"; done
}
# run INSECURE ORIGIN FUNCTION ARGUMENTS...: it, in a shell of its own, as the
# commands run it.
run() {
  local insecure="$1" path="$PATH"
  [[ "$2" != unknown ]] || path="$WORK/deaf:$PATH"
  shift 2
  [[ "$insecure" == yes ]] && insecure=1 || insecure=0
  DOTFILES_INSECURE="$insecure" PATH="$path" "${BASH:-bash}" -c 'set -euo pipefail; source "$1"; shift; "$@"' _ \
    "$WORK/tree/lib/dot/source-verify.sh" "$@" >/dev/null 2>"$WORK/err"
}

branch_row() {
  local tip="$9" old="$7" to
  facts "$1" "$2" "$3" "$4"
  [[ "$tip" != 4 ]] || tip="4-$5"
  [[ "$old" != 4 ]] || old="4-$5"
  remote_git update-ref refs/heads/main "refs/keep/$tip"
  [[ "$6" == - ]] || remote_git update-ref refs/tags/v0.1.0 "refs/keep/v0.1.0-${6%:*}-${6#*:}"
  checkout_git update-ref -d refs/remotes/origin/main
  checkout_git update-ref refs/remotes/origin/main "refs/keep/$old"
  checkout_git checkout -q -B main "refs/keep/$8"
  checkout_git config branch.main.remote origin
  checkout_git config branch.main.merge refs/heads/main
  if run "$1" "$2" _dot_update_branch "$CHECKOUT" main; then
    to="$(name_of "$(checkout_git rev-parse refs/remotes/origin/main)") $(name_of "$(checkout_git rev-parse HEAD)")"
  else
    to=refused
    # What is refused leaves everything where it was.
    [[ "$(name_of "$(checkout_git rev-parse refs/remotes/origin/main)") $(name_of "$(checkout_git rev-parse HEAD)")" == "$7 $8" && -z "$(checkout_git tag --list)" ]] ||
      to="refused, but moved"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9" "$to"
}
test_start "an_update_takes_what_the_model_says"
proof_replay source branch_row

release_row() {
  local signed=signed to n
  facts "$1" "$2" "$3" "$4"
  [[ "$5" == yes ]] || signed=unsigned
  for n in 8-1 9-2 10-3; do
    [[ "${n%-*}" == "$7" ]] || continue
    remote_git update-ref "refs/tags/v0.$7.0" "refs/keep/v0.$7.0-${n#*-}-$signed"
  done
  [[ "$7" == 9 ]] || signed=signed
  checkout_git update-ref refs/tags/v0.9.0 "refs/keep/v0.9.0-2-$signed"
  checkout_git checkout -q --detach v0.9.0
  if run "$1" "$2" _dot_update_release "$CHECKOUT"; then
    to="$(checkout_git describe --tags --exact-match HEAD)"
    to="${to#v0.}" to="${to%.0}"
  else
    to=refused
    [[ "$(checkout_git describe --tags --exact-match HEAD) $(checkout_git tag --list)" == "v0.9.0 v0.9.0" ]] || to="refused, but moved"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$to"
}
test_start "a_release_is_taken_as_the_model_says"
proof_replay source-release release_row

print_summary
