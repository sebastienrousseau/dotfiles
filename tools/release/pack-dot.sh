#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# pack-dot.sh --version <X.Y.Z> [--output <dir>]
#
# Stage the CLI and pack it as the release does: dot-<version>.tar.gz,
# dot-<version>.zip and the tree they hold, dot-<version>/, in <dir> (default:
# dist). The release, the install routes and the reproducibility check all run
# this one script. The same commit gives the same bytes in any folder, at any
# time, with GNU tar, gzip and zip of the same versions.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

usage() { echo 'Usage: pack-dot.sh --version <X.Y.Z> [--output <dir>]'; }

die() {
  printf 'pack-dot.sh: %s\n' "$1" >&2
  exit "${2:-1}"
}

# normalise <tree>: one timestamp and plain modes, whatever the umask of the
# checkout. ZIP stores DOS timestamps, which start in 1980.
normalise() {
  chmod -R u=rwX,go=rX "$1"
  find "$1" -exec touch -h -d '1980-01-01 00:00:00 UTC' {} +
}

pack() {
  local name="$1"
  # gzip -n: no file name or time in its header. zip -X -D: no owner fields and
  # no folder entries; its order is the list's. zip writes local time.
  TZ=UTC tar --sort=name --mtime='1970-01-01 00:00:00 UTC' \
    --owner=0 --group=0 --numeric-owner -cf - "$name" | gzip -n -9 >"$name.tar.gz"
  rm -f "$name.zip"
  find "$name" -type f -print | LC_ALL=C sort | TZ=UTC zip -q -X -D "$name.zip" -@
}

main() {
  local version="" out="dist" name
  while [[ $# -gt 0 ]]; do
    case "$1" in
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
  grep -q GNU <<<"$(tar --version 2>/dev/null)" || die "GNU tar is required"
  command -v zip >/dev/null 2>&1 || die "zip is required"

  name="dot-$version"
  mkdir -p "$out"
  bash "$ROOT/tools/release/stage-dot.sh" "$out/$name" >&2
  # cmd.exe launcher for Scoop.
  printf '@echo off\r\npowershell -ExecutionPolicy Bypass -NoProfile -File "%%~dp0dot.ps1" %%*\r\n' \
    >"$out/$name/bin/dot.cmd"
  normalise "$out/$name"
  (cd "$out" && pack "$name")
  printf '%s\n' "$out/$name.tar.gz" "$out/$name.zip"
}

main "$@"
