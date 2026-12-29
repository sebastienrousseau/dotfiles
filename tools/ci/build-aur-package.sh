#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# build-aur-package.sh <dot-X.Y.Z.tar.gz>
#
# As root in an Arch Linux container: first show that the PKGBUILD template
# refuses the archive, then render it for the archive as the release does,
# build the package as an ordinary user with its dependencies from pacman, lint
# it with namcap (errors fail), and install, use and remove it.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
archive="${1:-}"
if [[ ! -f "$archive" ]] || ! command -v pacman >/dev/null 2>&1; then
  echo "usage, on Arch Linux: build-aur-package.sh <dot-X.Y.Z.tar.gz>" >&2
  exit 2
fi
version="${archive##*/}"
version="${version#dot-}"
version="${version%.tar.gz}"

die() {
  echo "build-aur-package: $*" >&2
  exit 1
}

# as_builder <folder> <command>: makepkg does not run as root.
as_builder() { su builder -s /bin/bash -c "cd '$1' && $2"; }

# prepare: the template and the rendered PKGBUILD, each beside the archive.
prepare() {
  mkdir "$work/template" "$work/package"
  sed "s/^pkgver=.*/pkgver=$version/" "$ROOT/pkg/aur/PKGBUILD" >"$work/template/PKGBUILD"
  bash "$ROOT/tools/ci/render-route.sh" aur "$ROOT/pkg/aur/PKGBUILD" "$archive" >"$work/package/PKGBUILD"
  cp "$archive" "$work/template/"
  cp "$archive" "$work/package/"
  id builder >/dev/null 2>&1 || useradd -m builder
  chown -R builder "$work"
}

install_dependencies() {
  local needs
  as_builder "$work/package" 'makepkg --printsrcinfo >.SRCINFO'
  read -r -a needs <<<"$(sed -n 's/^\t\(make\)\{0,1\}depends = //p' "$work/package/.SRCINFO" | tr '\n' ' ')"
  pacman -Syu --noconfirm --needed namcap "${needs[@]}" >/dev/null
}

refuse_template() {
  if as_builder "$work/template" 'makepkg --verifysource' >"$work/log" 2>&1; then
    die "the template accepts an archive it does not know"
  fi
  grep -F "did not pass the validity check" "$work/log" ||
    die "makepkg refused the template for another reason: $(cat "$work/log")"
}

lint() {
  namcap "$work/package/PKGBUILD" "$1" >"$work/namcap"
  ! grep ' E: ' "$work/namcap" || die "namcap found errors"
}

work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
prepare
install_dependencies
refuse_template
as_builder "$work/package" makepkg
package="$(printf '%s\n' "$work/package/"*.pkg.tar.zst)"
lint "$package"
bash "$ROOT/tools/ci/package-smoke.sh" "$package" "$version"
