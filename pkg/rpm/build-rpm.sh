#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
#
# Build the RPM package for the `dot` CLI from a release archive.
# Needs rpmbuild and make: run it on Fedora, or in a Fedora container.
set -euo pipefail

usage() {
  echo 'Usage: build-rpm.sh --archive <dot-X.Y.Z.tar.gz> --version <X.Y.Z> [--output <dir>]'
}

die() {
  printf 'build-rpm.sh: %s\n' "$1" >&2
  exit "${2:-1}"
}

main() {
  local archive="" version="" out="." spec
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --archive) archive="${2:-}" ;;
      --version) version="${2:-}" ;;
      --output) out="${2:-}" ;;
      -h | --help)
        usage
        return 0
        ;;
      *) die "unknown option: $1" 2 ;;
    esac
    shift $(($# > 1 ? 2 : 1))
  done
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "--version X.Y.Z is required" 2
  [[ -f "$archive" ]] || die "archive not found: ${archive:-(none given)}"
  command -v rpmbuild >/dev/null 2>&1 || die "rpmbuild is required"

  spec="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/dot.spec"
  work="$(mktemp -d)" # not local: the trap runs after main returns
  trap 'rm -rf "${work:?}"' EXIT
  mkdir -p "$work/SOURCES" "$out"
  cp "$archive" "$work/SOURCES/dot-$version.tar.gz"
  # No %{?dist} in the name: the package holds scripts only, and the same file
  # installs on every Fedora.
  # With SOURCE_DATE_EPOCH set, the build date and every file's date come from
  # it (the two spellings are for rpm before and after 4.20), and the package
  # does not name the machine that built it: same archive, same bytes.
  rpmbuild -bb --define "_topdir $work" --define "pkg_version $version" \
    --define 'dist %{nil}' --define '_buildhost localhost' \
    --define 'use_source_date_epoch_as_buildtime 1' \
    --define 'clamp_mtime_to_source_date_epoch 1' \
    --define 'build_mtime_policy clamp_to_source_date_epoch' "$spec" >&2
  cp "$work/RPMS/noarch/dotfiles-cli-$version-1.noarch.rpm" "$out/"
  printf '%s\n' "$out/dotfiles-cli-$version-1.noarch.rpm"
}

main "$@"
