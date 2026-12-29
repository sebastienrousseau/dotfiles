#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# bin/dot-bootstrap from start to end against stubbed curl, git and nix:
# what it installs, clones, checks and applies, in which order, and the
# message for each step that fails. test_dot_bootstrap_signed_tag.sh checks
# the signature itself with real git and real keys.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-bootstrap-run.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

SYS="$(host_path_without "$WORK/sys" nix curl git sha256sum shasum)"
# The digest the reviewed manifest lists for the Nix installer.
NIX_SHA="$(awk '/nixos/ { print $1 }' "$REPO_ROOT/security/remote-installers.sha256")"

# The clone's tags, listed by a real git: enough of them that a reader which
# leaves after the first line would stop it.
REAL_GIT="$(command -v git)"
TAGS="$WORK/tags"
export REAL_GIT TAGS
git init -q "$TAGS"
git -C "$TAGS" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m t
commit="$(git -C "$TAGS" rev-parse HEAD)"
for ((i = 1; i <= 4000; i++)); do echo "create refs/tags/v0.9.$i $commit"; done | git -C "$TAGS" update-ref --stdin
git -C "$TAGS" update-ref refs/tags/v0.10.0 "$commit"

# stub <name> <body>: an executable in the case that logs its call first.
stub() {
  printf '#!/usr/bin/env bash\nprintf "%s %%s\\n" "$*" >>"$CASE/calls"\n%s\n' "$1" "$2" >"$C/bin/$1"
  chmod +x "$C/bin/$1"
}

# new_case NAME: a case directory in C whose stubs all succeed: git knows
# two signed releases, and `git verify-tag` keeps the signers it was given.
new_case() {
  C="$WORK/$1"
  mkdir -p "$C/home" "$C/bin"
  : >"$C/calls"
  stub nix 'exit 0'
  stub git '
case " $* " in
  *" clone "*) mkdir -p "${@: -1}" ;;
  *" for-each-ref "*) exec "$REAL_GIT" -C "$TAGS" "${@:3}" ;;
  *" verify-tag "*) for a in "$@"; do case "$a" in gpg.ssh.allowedSignersFile=*) cp "${a#*=}" "$CASE/signers" ;; esac; done ;;
  *" cat-file tag "*) printf "object x\ntag %s\n\nmessage\n" "${@: -1}" ;;
esac
exit 0'
}

# without_nix: the case starts with no nix; the downloaded installer puts a
# nix stub in place, as the real one puts it on PATH.
without_nix() {
  mv "$C/bin/nix" "$C/nix"
  stub curl '
while [[ $# -gt 0 ]]; do
  case "$1" in -o) out="$2"; shift ;; esac
  shift
done
printf "#!/bin/sh\necho \"installer \$*\" >>\"%s/calls\"\ncp \"%s/nix\" \"%s/bin/nix\"\n" "$CASE" "$CASE" "$CASE" >"$out"'
}

run_bootstrap() {
  RC=0
  OUT="$(env -u DOTFILES_DIR CASE="$C" HOME="$C/home" TMPDIR="$C" PATH="$C/bin:$SYS" \
    bash "$REPO_ROOT/bin/dot-bootstrap" 2>&1 </dev/null)" || RC=$?
}

# ── a machine that has nix ──────────────────────────────────────────────

test_start "bootstrap_applies_the_newest_release"
new_case ready
run_bootstrap
D="$C/home/.dotfiles"
assert_equals "0" "$RC" "the bootstrap succeeds"
assert_equals "git clone https://github.com/sebastienrousseau/dotfiles.git $D
git -C $D fetch --quiet --tags origin
git -C $D for-each-ref --count=1 --sort=-v:refname --format=%(refname:short) refs/tags/v*" "$(head -n 3 "$C/calls")" "it clones and lists the releases"
assert_contains "verify-tag v0.10.0" "$(cat "$C/calls")" "checks the newest one's signature"
assert_equals "$(awk '!/^#/ && NF' "$REPO_ROOT/KEYS.asc")" "$(cat "$C/signers")" "against the keys of KEYS.asc"
assert_equals "git -C $D -c advice.detachedHead=false checkout --quiet v0.10.0
nix shell --inputs-from . nixpkgs#chezmoi -c chezmoi apply --force
nix develop" "$(tail -n 3 "$C/calls")" "and applies that release, then opens its shell"
assert_contains "Nix is already installed." "$OUT" "nix is not installed again"
assert_contains "Using signed release v0.10.0" "$OUT" "the release is named"
assert_equals "experimental-features = nix-command flakes" "$(cat "$C/home/.config/nix/nix.conf")" "flakes are turned on"

test_start "bootstrap_again_keeps_what_is_there"
printf 'experimental-features = flakes\n' >"$C/home/.config/nix/nix.conf"
: >"$C/calls"
run_bootstrap
assert_equals "0" "$RC" "a second run succeeds"
assert_contains "Dotfiles repository already exists at $D" "$OUT" "it says the repository is there"
assert_not_contains "clone" "$(cat "$C/calls")" "and does not clone it"
assert_equals "experimental-features = flakes" "$(cat "$C/home/.config/nix/nix.conf")" "the user's nix.conf is as it was"

test_start "bootstrap_uses_colours_only_where_they_are_wanted"
new_case plain
NO_COLOR=1 run_bootstrap
assert_equals "0" "$(LC_ALL=C grep -c $'\033' <<<"$OUT")" "none with NO_COLOR"
NO_COLOR="" run_bootstrap
assert_contains $'\033[0;34m==>' "$OUT" "and a blue arrow without it"

# ── a release that cannot be used ───────────────────────────────────────

# refused NAME PATTERN BODY MESSAGE: when git fails on PATTERN with BODY, the
# bootstrap stops with MESSAGE and nothing is applied.
refused() {
  new_case "$1"
  stub git "case \" \$* \" in
  *\" clone \"*) mkdir -p \"\${@: -1}\" ;;
  *\" $2 \"*) $3 ;;
  *\" for-each-ref \"*) echo v0.10.0 ;;
  *\" cat-file tag \"*) echo tag v0.10.0 ;;
esac"
  run_bootstrap
  assert_equals "1" "$RC" "$1: the bootstrap fails"
  assert_contains "$4" "$OUT" "$1: and says why"
  assert_not_contains "nix" "$(cat "$C/calls")" "$1: nothing is applied"
}

test_start "bootstrap_stops_without_a_usable_release"
refused fetch "fetch" "exit 1" "Could not fetch release tags"
refused none "for-each-ref" ":" "No release tag found in $WORK/none/home/.dotfiles"
refused unsigned "verify-tag" "exit 1" "Release tag v0.10.0 is not signed by a pinned release key"
refused checkout "checkout" "exit 1" "Could not check out v0.10.0"

# ── a machine without nix ───────────────────────────────────────────────

test_start "bootstrap_installs_nix_first"
for tool in sha256sum shasum; do
  new_case "install-$tool"
  without_nix
  stub "$tool" "echo \"$NIX_SHA  installer\""
  run_bootstrap
  assert_equals "0" "$RC" "the bootstrap succeeds with $tool"
  assert_contains "Installing Nix Package Manager..." "$OUT" "it says it installs nix"
  assert_contains "https://releases.nixos.org/nix/nix-" "$(grep '^curl' "$C/calls")" "from a numbered release"
  assert_contains "installer --daemon" "$(cat "$C/calls")" "runs its installer for every user"
  assert_contains "chezmoi apply --force" "$(cat "$C/calls")" "and goes on with the nix it installed"
  assert_equals "" "$(find "$C" -maxdepth 1 -name 'tmp.*' -print)" "the installer is removed"
done

# nix_refused NAME MESSAGE: the bootstrap stops with MESSAGE before the
# installer runs or anything is cloned.
nix_refused() {
  run_bootstrap
  assert_equals "1" "$RC" "$1: the bootstrap fails"
  assert_contains "$2" "$OUT" "$1: and says why"
  assert_not_contains "installer --daemon" "$(cat "$C/calls")" "$1: the installer does not run"
  assert_not_contains "git" "$(cat "$C/calls")" "$1: nothing is cloned"
  assert_equals "" "$(find "$C" -maxdepth 1 -name 'tmp.*' -print)" "$1: the download is removed"
}

test_start "bootstrap_stops_on_a_bad_nix_installer"
new_case offline
without_nix
stub curl 'exit 22'
nix_refused offline "Failed to download Nix installer"
new_case tampered
without_nix
stub sha256sum "echo 0000  installer"
nix_refused tampered "Nix installer checksum mismatch (expected $NIX_SHA, got 0000)"
new_case notool
without_nix
nix_refused notool "No SHA-256 tool (sha256sum or shasum) to verify the Nix installer"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
