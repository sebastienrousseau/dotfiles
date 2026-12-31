#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# `dot system update` and `dot config update` apply only what an accepted
# signer signed (lib/dot/source-verify.sh). They used to run `chezmoi update`,
# which pulls and applies whatever the remote has.
#
# git, ssh-keygen and gpg are real, on throwaway repositories and keys; the
# installed tree is a copy that trusts those keys. chezmoi is a stand-in that
# records its calls and the commit it was given.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

for tool in git ssh-keygen gpg; do
  command -v "$tool" >/dev/null 2>&1 && continue
  echo "SKIP: $tool is not installed"
  echo "RESULTS:0:0:0"
  exit 0
done

# A short path: gpg-agent's socket must fit in 108 characters.
WORK="$(cd "$(mktemp -d /tmp/dot-upd.XXXXXX)" && pwd -P)"
cleanup() {
  GNUPGHOME="$WORK/gpg" gpgconf --kill all >/dev/null 2>&1
  rm -rf "${WORK:?}"
}
trap cleanup EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 HOME="$WORK/home" GNUPGHOME="$WORK/gpg" \
  XDG_CONFIG_HOME="$WORK/home/.config" XDG_STATE_HOME="$WORK/home/.local/state"
mkdir -p "$WORK/bin" "$WORK/tree/lib" "$HOME" "$WORK/sebastienrousseau" "$WORK/someone"
mkdir -m 700 "$GNUPGHOME"

# ── keys: the maintainer's, a stranger's, GitHub's and one it changed to ──
for key in maintainer stranger; do
  ssh-keygen -q -t ed25519 -N '' -C "$key" -f "$WORK/$key" >/dev/null
done
signers() { printf 't@example.invalid namespaces="git" %s\n' "$(cut -d' ' -f1,2 "$WORK/$1.pub")"; }
for key in github changed; do
  gpg --batch --quiet --passphrase '' --quick-generate-key "$key@example.invalid" ed25519 sign never 2>/dev/null
done

# ── the installed tree, trusting them ─────────────────────────────────────
mkdir -p "$WORK/tree/scripts" "$WORK/tree/plugins"
trace_copy "$REPO_ROOT/lib/dot" "$WORK/tree/lib/dot"
trace_copy "$REPO_ROOT/scripts/ops" "$WORK/tree/scripts/ops"
trace_copy "$REPO_ROOT/plugins/system" "$WORK/tree/plugins/system"
SIGNERS="$(signers maintainer)" awk '
  /^DOTFILES_ALLOWED_SIGNERS=/ { print "DOTFILES_ALLOWED_SIGNERS='\''" ENVIRON["SIGNERS"] "'\''"; skip = 1 }
  !skip { print }
  skip && /'\''$/ { skip = 0 }' "$REPO_ROOT/install.sh" >"$WORK/tree/install.sh"
gpg --batch --armor --export github@example.invalid >"$WORK/tree/lib/dot/github-web-flow.asc"
cat >"$WORK/bin/chezmoi" <<'STUB'
#!/usr/bin/env bash
[[ "$1" != source-path ]] || { printf '%s/defaults\n' "$CHECKOUT"; exit 0; }
echo "$* at $(git -C "$CHECKOUT" log -1 --format=%s)" >>"$CALLS"
STUB
chmod +x "${WORK:?}/bin/chezmoi"
awk '$1 ~ /^_upgrade_(dotfiles|checkout_is_clean)[a-z_]*\(\)$/ { on = 1 } on { print } on && /^}$/ { on = 0 }' \
  "$REPO_ROOT/plugins/system/libexec/system.sh" >"$WORK/phase.sh"

# ── repositories ──────────────────────────────────────────────────────────
# publish SIGNER SUBJECT [TAG]: commit (and tag, always by the maintainer
# unless TAGGER says who) to $REMOTE's main.
fixture_git() { git -C "$WORK/dev" -c user.name=t -c user.email=t@example.invalid "$@"; }
sign_as() {
  case "$1" in
    none) SIGN=(-c commit.gpgsign=false -c tag.gpgsign=false) ;;
    maintainer | stranger) SIGN=(-c gpg.format=ssh -c user.signingkey="$WORK/$1" -c commit.gpgsign=true -c tag.gpgsign=true) ;;
    *) SIGN=(-c user.signingkey="$1@example.invalid" -c commit.gpgsign=true -c tag.gpgsign=true) ;;
  esac
}
publish() {
  sign_as "$1"
  echo "$2" >"$WORK/dev/defaults/file"
  fixture_git add -A && fixture_git "${SIGN[@]}" commit -q -m "$2"
  if [[ -n "${3:-}" ]]; then
    sign_as "${TAGGER:-maintainer}"
    fixture_git "${SIGN[@]}" tag -a -m "$3" "$3"
  fi
  fixture_git push -q "$REMOTE" main --tags
}
# setup REMOTE [TAG]: a remote with one release, and a checkout of it: on main,
# or, given a tag, the shallow one at that tag that install.sh makes.
setup() {
  REMOTE="$WORK/$1" CHECKOUT="$WORK/checkout"
  rm -rf "${WORK:?}/dev" "${REMOTE:?}" "${CHECKOUT:?}"
  git init -q --bare -b main "$REMOTE" && git init -q -b main "$WORK/dev"
  mkdir "$WORK/dev/defaults"
  publish maintainer one v0.1.0
  if [[ -n "${2:-}" ]]; then
    git -c advice.detachedHead=false clone -q --depth 1 --branch "$2" "file://$REMOTE" "$CHECKOUT" 2>/dev/null
  else
    git clone -q "$REMOTE" "$CHECKOUT"
  fi
  git -C "$CHECKOUT" config user.name t && git -C "$CHECKOUT" config user.email t@example.invalid
}
OURS=sebastienrousseau/dotfiles.git
at() { git -C "$CHECKOUT" log -1 --format=%s; }

# update system|config [VAR=value...]: run it. Sets RC, OUT and CALLED.
update() {
  local how="$1"
  shift
  : >"$WORK/calls"
  RC=0
  if [[ "$how" == system ]]; then
    set -- "$@" bash -c 'set -euo pipefail; source "$1/lib/dot/source-verify.sh"; source "$1/lib/dot/mise-source.sh"; source "$2"; _upgrade_dotfiles' _ "$WORK/tree" "$WORK/phase.sh"
  else
    set -- "$@" bash "$WORK/tree/scripts/ops/chezmoi-update.sh"
  fi
  # A coverage run counts the copy's lines for the originals, by COV_ROOT.
  OUT="$(env COV_ROOT="$WORK/tree" PATH="$WORK/bin:$PATH" CHECKOUT="$CHECKOUT" CALLS="$WORK/calls" GNUPGHOME="$WORK/home/.gnupg" "$@" 2>&1 </dev/null)" || RC=$?
  CALLED="$(cat "$WORK/calls")"
}
refused() { # refused WHAT REASON: nothing moved, nothing applied, and it says why
  assert_not_equals "0" "$RC" "$1: it fails"
  assert_equals "one|" "$(at)|$CALLED" "$1: nothing is taken or applied"
  assert_contains "$2" "$OUT" "$1: and it says why"
}

for how in system config; do
  flag="$([[ "$how" == system ]] && echo --no-tty || echo --force)"

  test_start "${how}_update_takes_what_an_accepted_signer_signed"
  setup "$OURS"
  publish maintainer two
  update "$how"
  assert_equals "0|two|apply $flag at two" "$RC|$(at)|$CALLED" "the maintainer: $OUT"
  publish github three
  update "$how"
  assert_equals "0|three|apply $flag at three" "$RC|$(at)|$CALLED" "a pull request merged by GitHub: $OUT"
  update "$how"
  assert_equals "0|three|apply $flag at three" "$RC|$(at)|$CALLED" "and nothing new still applies"
  assert_equals "## main...origin/main" "$(git -C "$CHECKOUT" status --short --branch)" "the checkout is level with its remote"

  test_start "${how}_update_refuses_the_rest"
  setup "$OURS"
  publish none two
  update "$how"
  refused "unsigned" "signed neither by the maintainer (KEYS.asc) nor by GitHub"
  assert_equals "one" "$(git -C "$CHECKOUT" log -1 --format=%s origin/main)" "nor offered to the next git command"
  update "$how"
  refused "unsigned, asked again" "Refused: commit"
  update "$how" DOTFILES_INSECURE=1
  assert_equals "0|two" "$RC|$(at)" "DOTFILES_INSECURE=1 takes it"
  assert_contains "WARNING: DOTFILES_INSECURE=1" "$OUT" "with a warning"
  setup "$OURS"
  publish stranger two
  update "$how"
  refused "a stranger's SSH key" "signed neither by"
  setup "$OURS"
  publish github two
  forged="$(fixture_git cat-file commit HEAD | sed 's/^two$/forged/' | fixture_git hash-object -t commit -w --stdin)"
  fixture_git push -q --force "$REMOTE" "$forged:refs/heads/main"
  update "$how"
  refused "a commit changed after GitHub signed it" "signed neither by"

  test_start "${how}_update_says_when_it_is_offline"
  setup "$OURS"
  mv "$REMOTE" "$REMOTE.away"
  update "$how"
  refused "no remote" "could not be reached (offline?)"
  rm -rf "${REMOTE:?}.away"
done

test_start "a_key_of_the_users_own_keyring_is_not_an_accepted_signer"
setup "$OURS"
publish changed two
mkdir -m 700 "$HOME/.gnupg"
gpg --batch --export changed@example.invalid | GNUPGHOME="$HOME/.gnupg" gpg --batch --quiet --no-autostart --import 2>/dev/null
TAGGER=changed publish changed three v0.2.0
update system
refused "though git verify-commit accepts it" "release v0.2.0 is not signed by a key of KEYS.asc"

test_start "without_a_way_to_check_github_the_newest_release_is_used"
setup "$OURS"
publish github two v0.2.0
publish github three
mkdir -p "$WORK/nogpg"
for tool in bash git ssh-keygen env sed awk grep cat rm mktemp mkdir dirname sort tail cut date; do
  ln -sf "$(command -v "$tool")" "$WORK/nogpg/$tool"
done
update system PATH="$WORK/bin:$WORK/nogpg"
assert_equals "0|two|apply --no-tty at two" "$RC|$(at)|$CALLED" "no gpg, as on a new Mac: $OUT"
assert_contains "newest signed release, v0.2.0, is used" "$OUT" "and it says so"
update system PATH="$WORK/bin:$WORK/nogpg"
assert_equals "0|two" "$RC|$(at)" "and again"
publish changed four v0.3.0
update system
assert_equals "0|four" "$RC|$(at)" "GitHub signing with a new key"
publish github five
update system
publish github six
update system PATH="$WORK/bin:$WORK/nogpg"
assert_equals "0|five|five" "$RC|$(at)|$(git -C "$CHECKOUT" log -1 --format=%s origin/main)" "never back to a release older than what is there"

test_start "an_older_signed_commit_is_not_an_update"
setup "$OURS"
publish github two
publish github three
update system
fixture_git push -q --force "$REMOTE" HEAD~1:main
update system
assert_equals "1|three|" "$RC|$(at)|$CALLED" "our branch going back is refused"
assert_contains "history of the remote branch was rewritten" "$OUT" "and it says why"

test_start "someone_elses_remote_is_not_locked_out"
setup someone/dotfiles.git
publish none two
update system
assert_equals "0|two" "$RC|$(at)" "a fork updates, unsigned"
assert_contains "signatures are not checked" "$OUT" "and is told so"
signers stranger >"$WORK/my-signers"
git -C "$CHECKOUT" config dotfiles.allowedSigners "$WORK/my-signers"
publish none three
update system
assert_equals "1|two|" "$RC|$(at)|$CALLED" "its owner can ask for the check"
assert_contains "dotfiles.allowedSigners" "$OUT" "which says what refused it"
publish stranger four
update system
assert_equals "0|four" "$RC|$(at)" "and then what they signed is taken"
fixture_git -c commit.gpgsign=false commit -q --amend --allow-empty -m rewritten
fixture_git push -q --force "$REMOTE" main
git -C "$CHECKOUT" config --unset dotfiles.allowedSigners
update config
assert_equals "0|rewritten" "$RC|$(at)" "a fork's own history may be rewritten, as git pull --rebase allows"

# Where a fetch goes is what git says, not what the first setting says.
test_start "our_repository_is_known_by_what_git_fetches"
setup "$OURS"
publish none two
git -C "$CHECKOUT" config --add remote.origin.url "$WORK/someone/dotfiles.git"
update system
refused "a second url after ours" "signed neither by"
setup "$OURS"
publish none two
git -C "$CHECKOUT" config "url.$WORK/sebastienrousseau/.insteadOf" dots:
git -C "$CHECKOUT" config remote.origin.url dots:dotfiles.git
update config
refused "a short name for ours" "signed neither by"
setup "$OURS"
publish none two
git -C "$CHECKOUT" config remote.origin.url mirror:sebastienrousseau/dotfiles
git -C "$CHECKOUT" config "url.$WORK/sebastienrousseau/dotfiles.git.insteadOf" mirror:sebastienrousseau/dotfiles
update system
refused "ours by way of a mirror" "signed neither by"

setup "$OURS"
publish none two
# grep stops at the first of them while the rest is still to come: that is a
# match, not the end of one.
for ((i = 0; i < 2000; i++)); do printf '\turl = https://example.invalid/a/long/address/%s.git\n' "$i"; done >"$WORK/many"
{
  printf '[remote "origin"]\n'
  cat "$WORK/many"
} >>"$CHECKOUT/.git/config"
update system
refused "ours before many others" "signed neither by"

test_start "a_setting_git_cannot_read_is_no_permission"
setup someone/dotfiles.git
publish none two
git -C "$CHECKOUT" config dotfiles.allowedSigners "~no-such-user-here/signers"
update system
refused "whose signers were asked for" "git cannot read the setting dotfiles.allowedSigners"

test_start "local_work_survives"
setup "$OURS"
publish maintainer two
echo mine >"$CHECKOUT/mine" && git -C "$CHECKOUT" add mine
update system
assert_equals "75|one|" "$RC|$(at)|$CALLED" "system update leaves a dirty checkout alone"
update config
assert_equals "0|two|mine" "$RC|$(at)|$(cat "$CHECKOUT/mine")" "config update keeps the edit"
git -C "$CHECKOUT" commit -q -m local
publish maintainer three
update system
assert_equals "75|local|" "$RC|$(at)|$CALLED" "system update leaves local commits alone"
update config
assert_equals "0|local three" "$RC|$(git -C "$CHECKOUT" log -2 --format=%s | paste -sd' ' -)" "config update puts them on top"

test_start "config_update_passes_its_flags_on"
setup "$OURS"
update config DOTFILES_CHEZMOI_UPDATE_FLAGS="--recurse-submodules=false --exclude scripts"
assert_equals "apply --exclude scripts --force at one" "$CALLED" "those that apply has"
update config DOTFILES_CHEZMOI_UPDATE_FLAGS="--apply=false"
assert_equals "0|" "$RC|$CALLED" "and applies nothing if so asked"
publish maintainer two
update config DOTFILES_CHEZMOI_UPDATE_FLAGS="--dry-run"
assert_equals "apply --dry-run --force at one" "$CALLED" "a dry run leaves the checkout alone too"

test_start "an_installed_release_moves_to_the_next"
setup "$OURS" v0.1.0
update system
assert_equals "0|one|apply --no-tty at one" "$RC|$(at)|$CALLED" "the newest release applies: $OUT"
publish none two v0.9.0
publish none three v0.10.0
publish none four
update system
assert_equals "0|three|apply --no-tty at three" "$RC|$(at)|$CALLED" "to the highest version, signed by the maintainer: $OUT"
assert_equals "true" "$(git -C "$CHECKOUT" rev-parse --is-shallow-repository)" "a shallow checkout stays shallow"
echo edit >>"$CHECKOUT/defaults/file"
update config
assert_equals "75|" "$RC|$CALLED" "local edits are left alone"

test_start "an_installed_release_refuses_a_bad_one"
setup "$OURS" v0.1.0
TAGGER=stranger publish github two v0.2.0
update system
refused "a stranger's tag" "release v0.2.0 is not signed by a key of KEYS.asc"
update system DOTFILES_INSECURE=1
assert_equals "0|two" "$RC|$(at)" "DOTFILES_INSECURE=1 takes it"
setup "$OURS" v0.1.0
fixture_git push -q "$REMOTE" "$(fixture_git rev-parse v0.1.0):refs/tags/v0.2.0"
update system
refused "an old release under a new name" "release v0.2.0 is not signed"
assert_equals "v0.1.0" "$(git -C "$CHECKOUT" tag)" "what was refused leaves no tag"
fixture_git push -q "$REMOTE" --delete v0.2.0
publish maintainer two v0.2.0
update system
assert_equals "0|two" "$RC|$(at)" "so the right release of that name is taken: $OUT"
setup "$OURS" v0.1.0
sign_as stranger
fixture_git "${SIGN[@]}" tag -a -m v9.0.0 v9.0.0 'v0.1.0^{}' && fixture_git push -q "$REMOTE" v9.0.0
update system
refused "a stranger's name for the release that is here" "release v9.0.0 is not signed"
fixture_git push -q "$REMOTE" --delete v9.0.0 && fixture_git tag -d v9.0.0 >/dev/null
publish maintainer two v0.2.0
update system
assert_equals "0|two" "$RC|$(at)" "and does not stop the next one: $OUT"
setup "$OURS" v0.1.0
mv "$REMOTE" "$REMOTE.away"
update system
refused "no remote" 'No release could be read from the remote "origin" (offline?)'
setup "$OURS" v0.1.0
git -C "$CHECKOUT" -c user.name=t commit -q --allow-empty -m one
update system
refused "a detached commit that is no release" "checkout is detached"

test_start "without_the_installers_check_nothing_passes"
setup "$OURS"
publish maintainer two
mv "$WORK/tree/install.sh" "$WORK/tree/install.away"
update system
refused "no install.sh" "install.sh, which holds the signer check, is missing"
mv "$WORK/tree/install.away" "$WORK/tree/install.sh"

test_start "a_checkout_git_cannot_read_is_not_left_to_chezmoi"
setup "$OURS"
rm "${WORK:?}/nogpg/git"
sed 's/git -C.*format=%s/echo nogit/' "$WORK/bin/chezmoi" >"$WORK/nogpg/chezmoi"
chmod +x "${WORK:?}/nogpg/chezmoi"
update system PATH="$WORK/nogpg"
assert_equals "1|" "$((RC != 0))|$CALLED" "no git: chezmoi's own would pull unchecked"

test_start "an_account_without_the_dotfiles_has_nothing_to_update"
CHECKOUT="$WORK/none" update system HOME="$WORK/none"
assert_equals "75|" "$RC|$CALLED" "the phase is skipped, and chezmoi is not asked to update"
assert_contains "not installed in this account" "$OUT" "and says why"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
