#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# build-release.sh --version <X.Y.Z> [--output <dir>]
#
# Build what release-package-dot.yml publishes for the CLI, unsigned, in <dir>
# (default: dist): the installer, the .tar.gz and .zip, the .deb, the .rpm and
# their checksums. The packages are built in containers pinned by digest, so
# this needs docker or podman (DOT_CONTAINER names another). Every date in them
# is the commit's (SOURCE_DATE_EPOCH overrides it): one commit, one result.
# The compiled helpers come from build-go-helpers.sh.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEB_IMAGE="debian:13@sha256:db311a288aef4e4e0a3c2c1de9a948150774c7a16ac449fc117c899faff8902c"
RPM_IMAGE="fedora:45@sha256:a7d72ba2745b100a3351087472e5ee7b2450af7cf331e7673007e3817612839c"

usage() { echo 'Usage: build-release.sh --version <X.Y.Z> [--output <dir>]'; }

die() {
  printf 'build-release.sh: %s\n' "$1" >&2
  exit "${2:-1}"
}

container_engine() {
  local engine
  for engine in "${DOT_CONTAINER:-}" docker podman; do
    [[ -z "$engine" ]] || ! command -v "$engine" >/dev/null 2>&1 || {
      printf '%s\n' "$engine"
      return 0
    }
  done
  die "docker or podman is required"
}

# in_container <image> <command>: run it with the repository at /src, read
# only, and the output folder at /out.
in_container() {
  "$ENGINE" run --rm -e VERSION -e SOURCE_DATE_EPOCH -v "$ROOT:/src:ro" -v "$OUT:/out" \
    "docker.io/library/$1" bash -euo pipefail -c "$2"
}

build_packages() {
  in_container "$DEB_IMAGE" '
    apt-get update -qq
    apt-get install -y -qq --no-install-recommends make >/dev/null
    bash /src/pkg/deb/build-deb.sh --source "/out/dot-$VERSION" --version "$VERSION" --output /out'
  in_container "$RPM_IMAGE" '
    dnf install -y -q rpm-build make >/dev/null
    bash /src/pkg/rpm/build-rpm.sh --archive "/out/dot-$VERSION.tar.gz" --version "$VERSION" --output /out'
}

checksums() (
  cd "$OUT"
  sha256sum "dotfiles-install-$VERSION.sh" >"dotfiles-install-$VERSION.sh.sha256"
  sha256sum "dot-$VERSION.tar.gz" "dot-$VERSION.zip" \
    "dotfiles-cli_${VERSION}_all.deb" "dotfiles-cli-$VERSION-1.noarch.rpm" >"dot-$VERSION.SHA256SUMS"
)

main() {
  VERSION="" OUT="dist"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version) VERSION="${2:-}" ;;
      --output) OUT="${2:-}" ;;
      -h | --help)
        usage
        return 0
        ;;
      *) die "unknown option: $1" 2 ;;
    esac
    shift $(($# > 1 ? 2 : 1))
  done
  [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "--version X.Y.Z is required" 2
  ENGINE="$(container_engine)"
  SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct)}"
  export VERSION SOURCE_DATE_EPOCH
  mkdir -p "$OUT"
  OUT="$(cd "$OUT" && pwd)"

  install -m 0755 "$ROOT/install.sh" "$OUT/dotfiles-install-$VERSION.sh"
  bash "$ROOT/tools/release/pack-dot.sh" --version "$VERSION" --output "$OUT"
  build_packages
  checksums
  cat "$OUT/dot-$VERSION.SHA256SUMS"
}

main "$@"
