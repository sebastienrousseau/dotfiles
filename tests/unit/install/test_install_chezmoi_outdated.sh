#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install.sh with a chezmoi older than the release these dotfiles need. An old
# copy in ~/.local/bin (2.70.2) hid a current one later on PATH: the check ran
# before ~/.local/bin was put first, and accepted any version, so the apply
# stopped on a template the old copy cannot read. bootstrap_tools now checks
# the copy the rest of the script runs, and replaces one that is too old.
#
# install.sh is sourced, not run: the verified binary install is a stub that
# records its arguments and installs the version it was asked for.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-install-old-chezmoi.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/installer"
# A copy with no tools/ci beside it, so the embedded verifier is the path.
trace_copy "$REPO_ROOT/install.sh" "$WORK/installer/install.sh"

read -r -d '' CASE <<'CASE_EOF'
source "$INSTALLER" >/dev/null 2>&1
install_chezmoi_verified_embedded() {
  echo "verified $*" >>"$CALLS"
  printf '#!/bin/sh\necho "chezmoi version v%s, commit new"\n' "$1" >"$2/chezmoi"
  chmod +x "$2/chezmoi"
}
bootstrap_tools
echo "runs=$(chezmoi --version)"
CASE_EOF

# fake <dir> <version line>: a chezmoi in <dir> that reports <version line>.
fake() {
  mkdir -p "$1"
  printf '#!/bin/sh\necho "%s"\n' "$2" >"$1/chezmoi"
  chmod +x "$1/chezmoi"
}

# new_case <name>: a HOME with a ~/.local/bin that PATH leaves out, and a
# directory that is on PATH.
new_case() {
  C="$WORK/$1"
  mkdir -p "$C/home/.local/bin" "$C/path"
  : >"$C/calls"
}

bootstrap() {
  env -i HOME="$C/home" TMPDIR="$C" PATH="$C/path:/usr/bin:/bin" ${1:+"CHEZMOI_VERSION=$1"} \
    INSTALLER="$WORK/installer/install.sh" CALLS="$C/calls" \
    "$BASH" --norc --noprofile -c "$CASE" 2>&1
}

test_start "an_old_copy_in_local_bin_is_replaced"
new_case hidden
fake "$C/path" "chezmoi version v2.75.0, commit current"
fake "$C/home/.local/bin" "chezmoi version v2.70.2, commit old"
out="$(bootstrap)"
assert_contains "runs=chezmoi version v2.75.0" "$out" "the script runs a chezmoi that reads the templates"
assert_contains "verified 2.75.0 $C/home/.local/bin" "$(cat "$C/calls")" "from the checksum-verified install"
assert_contains "2.70.2" "$out" "and names the old version"

test_start "an_old_copy_elsewhere_is_superseded_without_homebrew"
new_case elsewhere
fake "$C/path" "chezmoi version v2.9.0, commit old"
printf '#!/bin/sh\necho "brew $*" >>"%s/calls"\n' "$C" >"$C/path/brew"
chmod +x "$C/path/brew"
out="$(bootstrap)"
assert_contains "runs=chezmoi version v2.75.0" "$out" "2.9 is older than 2.75"
assert_not_contains "brew" "$(cat "$C/calls")" "brew install does not upgrade, so it is not asked"

# keeps <name> <version line> <message>: a chezmoi that is left alone.
keeps() {
  new_case "$1"
  fake "$C/home/.local/bin" "$2"
  out="$(bootstrap "${4:-}")"
  assert_contains "runs=$2" "$out" "$3"
  assert_equals "" "$(cat "$C/calls")" "and nothing is installed ($1)"
}

test_start "a_current_newer_or_unversioned_chezmoi_is_kept"
keeps same "chezmoi version v2.75.0, commit x" "the pinned version is kept"
keeps patch "chezmoi version v2.75.1, commit x" "a later patch is kept"
keeps major "chezmoi version v3.0.0, commit x" "a later major is kept"
keeps dev "chezmoi version dev, commit x" "a development build is kept"
keeps pinned "chezmoi version v2.70.2, commit x" "CHEZMOI_VERSION sets the floor" 2.70.0

test_start "a_chezmoi_that_cannot_report_its_version_does_not_stop_the_install"
new_case broken
printf '#!/bin/sh\nexit 3\n' >"$C/path/chezmoi"
chmod +x "$C/path/chezmoi"
out="$(bootstrap)"
assert_not_contains "chezmoi installation failed" "$out" "the install goes on"
assert_contains "chezmoi already installed" "$out" "with the chezmoi that is there"

test_start "a_failed_download_stops_the_install"
new_case offline
fake "$C/home/.local/bin" "chezmoi version v2.70.2, commit old"
printf '#!/bin/sh\nexit 22\n' >"$C/path/curl"
chmod +x "$C/path/curl"
rc=0
# shellcheck disable=SC2016
out="$(env -i HOME="$C/home" TMPDIR="$C" PATH="$C/path:/usr/bin:/bin" CHEZMOI_SHA256="$(printf '0%.0s' {1..64})" \
  INSTALLER="$WORK/installer/install.sh" "$BASH" --norc --noprofile -c \
  'source "$INSTALLER"; bootstrap_tools; echo went-on' 2>&1)" || rc=$?
assert_equals "1" "$rc" "the real verified install fails when nothing downloads"
assert_contains "chezmoi installation failed" "$out" "and says so"
assert_not_contains "went-on" "$out" "instead of applying with the old chezmoi"

print_summary
