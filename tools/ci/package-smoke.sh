#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# package-smoke.sh <package.deb|.rpm|.pkg.tar.zst> <version>
#
# On a clean machine, a container of the distribution: install the package with
# apt, dnf or pacman, which finds its dependencies or fails, use it in a new
# home, and remove it. Fails unless the installed dot reports <version>, `dot
# doctor --json` runs and faults only what a home with no dotfiles applied
# lacks, the man page and licence are there, and removal leaves nothing.
# It installs packages: run it only where that is wanted.
# =============================================================================
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package="${1:-}"
version="${2:-}"
if [[ ! -f "$package" || -z "$version" ]]; then
  echo "usage: package-smoke.sh <package.deb|.rpm|.pkg.tar.zst> <version>" >&2
  exit 2
fi
package="$(cd "$(dirname "$package")" && pwd)/${package##*/}"

fail() {
  echo "package-smoke: $*" >&2
  exit 1
}

install_package() {
  case "$package" in
    *.deb)
      apt-get update -qq
      DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$package" >/dev/null
      ;;
    *.rpm) dnf install -y -q "$package" >/dev/null ;;
    *.pkg.tar.zst)
      # Arch supports no install against an older system: update it first.
      pacman -Syu --noconfirm --needed jq >/dev/null
      pacman -U --noconfirm "$package" >/dev/null
      ;;
    *) fail "not a .deb, .rpm or .pkg.tar.zst: $package" ;;
  esac
}

remove_package() {
  case "$package" in
    *.deb) apt-get purge -y -qq dotfiles-cli >/dev/null ;;
    *.rpm) dnf remove -y -q dotfiles-cli >/dev/null ;;
    *) pacman -Rs --noconfirm dot-cli-git >/dev/null ;;
  esac
}

owned_files() {
  case "$package" in
    *.deb) dpkg -L dotfiles-cli ;;
    *.rpm) rpm -ql dotfiles-cli ;;
    *) pacman -Qlq dot-cli-git ;;
  esac
}

check_files() {
  local list="$1" want
  for want in '/usr/share/man/man1/dot\.1(\.gz)?' '/usr/share/zsh/site-functions/_dot' \
    '/usr/share/(doc|licenses)/(dotfiles-cli|dot-cli-git)/(copyright|LICENSE-MIT)'; do
    grep -qE "^$want\$" "$list" || fail "the package has no file $want"
  done
}

# check_gone <list>: none of those files is left, nor the folder of its own.
check_gone() {
  local file left=""
  while IFS= read -r file; do
    [[ -d "$file" || ! (-e "$file" || -L "$file") ]] || left="$left $file"
  done <"$1"
  [[ -z "$left" ]] || fail "left after removal:$left"
  [[ ! -e /usr/lib/dotfiles ]] || fail "left after removal: /usr/lib/dotfiles"
}

install_package
work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
bash "$here/check-installed-dot.sh" "${package##*.}" "$version" /usr/bin/dot no-chezmoi
owned_files >"$work/files"
check_files "$work/files"
remove_package
check_gone "$work/files"
echo "package-smoke: OK (${package##*/})"
