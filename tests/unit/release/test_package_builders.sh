#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # code for the stand-ins
# tools/ci/package-smoke.sh, tools/ci/build-aur-package.sh and
# tools/release/build-release.sh with stand-ins for the package managers, the
# container engine and makepkg: what each is asked to do, in which order, and
# what makes the script fail. The release workflow runs them with the real ones.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/package-builders.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
STUBS="$WORK/stubs" BASE="$WORK/base" REPO="$WORK/repo"
mkdir -p "$STUBS" "$BASE" "$REPO"/{tools/ci,tools/release,pkg/aur} "$WORK/tmp"
for tool in basename bash cat cp dirname env find grep head install ls mkdir mktemp rm sed sha256sum sort tail tr; do
  real="$(type -P "$tool")" && ln -s "$real" "$BASE/$tool"
done
if [[ ! -e "$BASE/sha256sum" ]]; then
  printf '#!/bin/sh\nexec %s -a 256 "$@"\n' "$(type -P shasum)" >"$BASE/sha256sum"
  chmod +x "${BASE:?}/sha256sum"
fi

# stub NAME [CODE]: a program that writes down its words, then runs CODE.
stub() {
  printf '#!/bin/bash\necho "${0##*/}${*:+ $*}" >>"%s/calls"\n%s\n' "$WORK" "${2:-}" >"$STUBS/$1"
  chmod +x "${STUBS:?}/$1"
}
# run SCRIPT ARG...: SCRIPT of the copied repository. Sets OUT, RC and CALLS.
run() {
  local script="$1"
  shift
  : >"$WORK/calls"
  RC=0
  OUT="$(cd "$WORK" && env -i "${TRACE_ENV[@]}" HOME="$WORK/home" TMPDIR="$WORK/tmp" PATH="$STUBS:$BASE" ${SETTINGS[@]+"${SETTINGS[@]}"} \
    "$BASH" "$REPO/$script" "$@" 2>&1)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
}
SETTINGS=()

# ── package-smoke.sh ───────────────────────────────────────────────────
trace_copy "$REPO_ROOT/tools/ci/package-smoke.sh" "$REPO/tools/ci"
printf 'echo "check-installed-dot $*" >>"%s/calls"\nexit "$(cat "%s/dot-status")"\n' "$WORK" "$WORK" >"$REPO/tools/ci/check-installed-dot.sh"
echo 0 >"$WORK/dot-status"
owned() { printf '%s\n' "$@" >"$WORK/owned"; }
# Of the two names of the man page, the one that graphviz has not put here.
PAGE=/usr/share/man/man1/dot.1.gz
[[ ! -e "$PAGE" ]] || PAGE="${PAGE%.gz}"
FILES=("$PAGE" /usr/share/zsh/site-functions/_dot /usr/share/doc/dotfiles-cli/copyright)
owned "${FILES[@]}"
stub apt-get
stub dnf
stub dpkg "cat '$WORK/owned'"
stub rpm "cat '$WORK/owned'"
stub pacman "[ \"\$1\" != -Qlq ] || cat '$WORK/owned'"
for kind in deb rpm pkg.tar.zst zip; do : >"$WORK/dot.$kind"; done

smoke_test() {
  test_start "smoke_installs_checks_and_removes"
  run tools/ci/package-smoke.sh dot.deb 1.2.3
  assert_equals "0|package-smoke: OK (dot.deb)" "$RC|$OUT" "a .deb"
  assert_equals "apt-get update -qq
apt-get install -y -qq $WORK/dot.deb
check-installed-dot deb 1.2.3 /usr/bin/dot no-chezmoi
dpkg -L dotfiles-cli
apt-get purge -y -qq dotfiles-cli" "$CALLS" "with apt, by its full path"
  run tools/ci/package-smoke.sh dot.rpm 1.2.3
  assert_equals "0|dnf install -y -q $WORK/dot.rpm
check-installed-dot rpm 1.2.3 /usr/bin/dot no-chezmoi
rpm -ql dotfiles-cli
dnf remove -y -q dotfiles-cli" "$RC|$CALLS" "an .rpm with dnf"
  owned "${FILES[@]:0:2}" /usr/share/licenses/dot-cli-git/LICENSE-MIT
  run tools/ci/package-smoke.sh dot.pkg.tar.zst 1.2.3
  assert_equals "0|pacman -Syu --noconfirm --needed jq
pacman -U --noconfirm $WORK/dot.pkg.tar.zst
check-installed-dot zst 1.2.3 /usr/bin/dot no-chezmoi
pacman -Qlq dot-cli-git
pacman -Rs --noconfirm dot-cli-git" "$RC|$CALLS" "an Arch package with pacman"
  assert_equals "" "$(ls -A "$WORK/tmp")" "no temporary folder is left"
}

smoke_failures() {
  local words
  test_start "smoke_fails_when_the_package_is_wrong"
  owned "${FILES[@]:0:2}"
  run tools/ci/package-smoke.sh dot.deb 1.2.3
  assert_equals 1 "$RC" "a package without its licence"
  assert_contains "package-smoke: the package has no file /usr/share/(doc|licenses)" "$OUT" "is named"
  : >"$WORK/left"
  ln -s nowhere "$WORK/dangling"
  owned "${FILES[@]}" "$WORK/left" "$WORK/dangling" "$WORK/tmp"
  run tools/ci/package-smoke.sh dot.deb 1.2.3
  assert_equals "1|package-smoke: left after removal: $WORK/left $WORK/dangling" "$RC|$OUT" "files that stay fail; a shared folder does not"
  owned "${FILES[@]}"
  echo 3 >"$WORK/dot-status"
  run tools/ci/package-smoke.sh dot.deb 1.2.3
  assert_equals 3 "$RC" "a dot that does not work fails"
  assert_not_contains "purge" "$CALLS" "there"
  echo 0 >"$WORK/dot-status"
  run tools/ci/package-smoke.sh dot.zip 1.2.3
  assert_equals "1|" "$RC|$CALLS" "another kind of file is refused"
  assert_contains "not a .deb, .rpm or .pkg.tar.zst" "$OUT" "by name"
  for words in "" "dot.deb" "gone.deb 1.2.3"; do
    # shellcheck disable=SC2086 # none, one or two words
    run tools/ci/package-smoke.sh $words
    assert_equals "2|" "$RC|$CALLS" "usage: '$words'"
    assert_contains "usage: package-smoke.sh" "$OUT" "is shown"
  done
}

# ── build-aur-package.sh ───────────────────────────────────────────────
trace_copy "$REPO_ROOT/tools/ci/build-aur-package.sh" "$REPO/tools/ci"
printf 'pkgname=dot-cli-git\npkgver=0.0.0\n' >"$REPO/pkg/aur/PKGBUILD"
printf 'echo "rendered $1 ${3##*/}"\n' >"$REPO/tools/ci/render-route.sh"
: >"$WORK/dot-1.2.3.tar.gz"
# su runs the command as this user; makepkg knows the two folders apart.
stub su 'exec bash -c "${@: -1}"'
stub makepkg 'case "$1" in
  --printsrcinfo) printf "pkgbase = dot\n\tmakedepends = go\n\tdepends = git\n\tdepends = jq\n\toptdepends = fzf\n" ;;
  --verifysource)
    cat PKGBUILD >"$HOME/template-was"
    cat "$HOME/verify-says"
    exit "$(cat "$HOME/verify-status")"
    ;;
  *)
    cat PKGBUILD >"$HOME/package-was"
    ls >"$HOME/package-had"
    : >dot-cli-git-1.2.3.pkg.tar.zst
    ;;
esac'
stub namcap 'cat "$HOME/namcap-says"'
stub id 'exit 1'
stub useradd
stub chown
mkdir "$WORK/home"
echo "==> ERROR: One or more files did not pass the validity check!" >"$WORK/home/verify-says"
echo 1 >"$WORK/home/verify-status"
echo "dot W: a warning" >"$WORK/home/namcap-says"

aur_test() {
  local work
  test_start "aur_builds_lints_and_uses_the_package"
  owned "${FILES[@]:0:2}" /usr/share/licenses/dot-cli-git/LICENSE-MIT
  run tools/ci/build-aur-package.sh dot-1.2.3.tar.gz
  assert_equals 0 "$RC" "it succeeds: $OUT"
  work="$(sed -n 's/^chown -R builder //p' <<<"$CALLS")"
  assert_equals "useradd -m builder
chown -R builder $work
makepkg --printsrcinfo
pacman -Syu --noconfirm --needed namcap go git jq
makepkg --verifysource
makepkg
namcap $work/package/PKGBUILD $work/package/dot-cli-git-1.2.3.pkg.tar.zst
pacman -Syu --noconfirm --needed jq
pacman -U --noconfirm $work/package/dot-cli-git-1.2.3.pkg.tar.zst
check-installed-dot zst 1.2.3 /usr/bin/dot no-chezmoi" "$(grep -v '^id \|^su \|Qlq\|-Rs' <<<"$CALLS")" "each step in its order"
  assert_equals 3 "$(grep -c '^su builder ' <<<"$CALLS")" "makepkg runs as an ordinary user"
  assert_equals "pkgname=dot-cli-git
pkgver=1.2.3" "$(cat "$WORK/home/template-was")" "the template has the version alone"
  assert_equals "rendered aur dot-1.2.3.tar.gz" "$(cat "$WORK/home/package-was")" "the package is made from the rendered one"
  assert_contains "dot-1.2.3.tar.gz" "$(cat "$WORK/home/package-had")" "beside the archive"
  assert_false "[[ -e '$work' ]]" "the folder is removed"
  stub id
  run tools/ci/build-aur-package.sh dot-1.2.3.tar.gz
  assert_not_contains "useradd" "$CALLS" "a builder who is there is used"
}

aur_failures() {
  test_start "aur_fails_when_a_check_does"
  echo "dot E: an error" >"$WORK/home/namcap-says"
  run tools/ci/build-aur-package.sh dot-1.2.3.tar.gz
  assert_equals 1 "$RC" "namcap finds an error"
  assert_contains "namcap found errors" "$OUT" "which is said"
  assert_not_contains "pacman -U" "$CALLS" "nothing is installed"
  echo "curl: no network" >"$WORK/home/verify-says"
  run tools/ci/build-aur-package.sh dot-1.2.3.tar.gz
  assert_equals 1 "$RC" "a refusal for another reason is no proof"
  assert_contains "for another reason: curl: no network" "$OUT" "it is shown"
  echo 0 >"$WORK/home/verify-status"
  run tools/ci/build-aur-package.sh dot-1.2.3.tar.gz
  assert_equals "1|build-aur-package: the template accepts an archive it does not know" "$RC|$OUT" "an accepted archive is a failure"
  run tools/ci/build-aur-package.sh gone.tar.gz
  assert_equals "2|" "$RC|$CALLS" "no archive"
  mv "$STUBS/pacman" "$WORK/pacman"
  run tools/ci/build-aur-package.sh dot-1.2.3.tar.gz
  assert_equals "2|usage, on Arch Linux: build-aur-package.sh <dot-X.Y.Z.tar.gz>" "$RC|$OUT" "not on Arch Linux"
  mv "$WORK/pacman" "$STUBS/pacman"
}

# ── build-release.sh ───────────────────────────────────────────────────
trace_copy "$REPO_ROOT/tools/release/build-release.sh" "$REPO/tools/release"
echo installer >"$REPO/install.sh"
printf 'echo "pack-dot $*" >>"%s/calls"\n: >"$4/dot-$2.tar.gz"\n: >"$4/dot-$2.zip"\n' "$WORK" >"$REPO/tools/release/pack-dot.sh"
stub git 'echo 1700000000'
# The engine: makes the package that the image is for.
ENGINE='for word in "$@"; do case "$word" in *:/out) out="${word%:/out}" ;; esac; done
echo "VERSION=$VERSION SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH" >>"$HOME/../calls"
case "$*" in
  *library/debian:*) : >"$out/dotfiles-cli_${VERSION}_all.deb" ;;
  *library/fedora:*) : >"$out/dotfiles-cli-$VERSION-1.noarch.rpm" ;;
esac'

release_test() {
  test_start "release_builds_every_file"
  stub podman "$ENGINE"
  run tools/release/build-release.sh --version 1.2.3 --output out
  assert_equals 0 "$RC" "it succeeds: $OUT"
  assert_equals "dot-1.2.3.SHA256SUMS
dot-1.2.3.tar.gz
dot-1.2.3.zip
dotfiles-cli-1.2.3-1.noarch.rpm
dotfiles-cli_1.2.3_all.deb
dotfiles-install-1.2.3.sh
dotfiles-install-1.2.3.sh.sha256" "$(cd "$WORK/out" && LC_ALL=C ls)" "installer, archives, packages and checksums"
  assert_equals "OK" "$(cd "$WORK/out" && PATH="$BASE" sha256sum -c dot-1.2.3.SHA256SUMS dotfiles-install-1.2.3.sh.sha256 2>&1 | sed 's/.*: //' | sort -u)" "that are right"
  assert_equals "$(cat "$WORK/out/dot-1.2.3.SHA256SUMS")" "$OUT" "and shown"
  assert_equals "installer" "$(cat "$WORK/out/dotfiles-install-1.2.3.sh")" "the installer is install.sh"
  assert_true "[[ -x '$WORK/out/dotfiles-install-1.2.3.sh' ]]" "which can be run"
  assert_contains "pack-dot --version 1.2.3 --output $WORK/out" "$CALLS" "the archives come from pack-dot.sh"
  assert_equals 2 "$(grep -c '^VERSION=1.2.3 SOURCE_DATE_EPOCH=1700000000$' <<<"$CALLS")" "both containers get the commit's date"
  assert_equals 2 "$(grep -cE "^podman run --rm -e VERSION -e SOURCE_DATE_EPOCH -v $REPO:/src:ro -v $WORK/out:/out docker.io/library/(debian|fedora):[0-9]+@sha256:[0-9a-f]{64} bash" <<<"$CALLS")" \
    "in images pinned by digest, with the repository read only"
  assert_contains 'build-deb.sh --source "/out/dot-$VERSION" --version "$VERSION" --output /out' "$CALLS" "the .deb"
  assert_contains 'build-rpm.sh --archive "/out/dot-$VERSION.tar.gz" --version "$VERSION" --output /out' "$CALLS" "the .rpm"
}

release_choices() {
  local words
  test_start "release_engine_and_options"
  stub docker "$ENGINE"
  SETTINGS=(SOURCE_DATE_EPOCH=5)
  run tools/release/build-release.sh --version 1.2.3
  assert_contains "docker run" "$CALLS" "docker before podman"
  assert_contains "SOURCE_DATE_EPOCH=5" "$CALLS" "with the date that was given"
  assert_file_exists "$WORK/dist/dot-1.2.3.SHA256SUMS" "in dist unless told"
  stub mine "$ENGINE"
  SETTINGS=(DOT_CONTAINER=mine)
  run tools/release/build-release.sh --version 1.2.3
  assert_not_contains "docker run" "$CALLS" "DOT_CONTAINER comes first"
  SETTINGS=()
  rm "$STUBS/docker" "$STUBS/podman"
  run tools/release/build-release.sh --version 1.2.3 --output none
  assert_equals "1|build-release.sh: docker or podman is required" "$RC|$OUT" "without an engine it stops"
  assert_false "[[ -e '$WORK/none' ]]" "before it makes a folder"
  run tools/release/build-release.sh --help
  assert_equals "0|Usage: build-release.sh --version <X.Y.Z> [--output <dir>]" "$RC|$OUT" "--help"
  for words in "" "--version" "--version v1.2.3" "--version 1.2"; do
    # shellcheck disable=SC2086 # none, one or two words
    run tools/release/build-release.sh $words
    assert_equals "2|build-release.sh: --version X.Y.Z is required" "$RC|$OUT" "'$words' is no version"
  done
  run tools/release/build-release.sh --nope
  assert_equals "2|build-release.sh: unknown option: --nope" "$RC|$OUT" "an unknown option"
}

if [[ -e /usr/lib/dotfiles || -e "$PAGE" ]]; then
  test_skip "a package with these files is installed here"
else
  smoke_test
  smoke_failures
  aur_test
fi
aur_failures
release_test
release_choices

print_summary
