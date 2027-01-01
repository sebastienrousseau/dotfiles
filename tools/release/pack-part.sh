#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# pack-part.sh <part> [--from <checkout>] [--output <folder>]
#
# Pack plugins/<part> of a checkout as `dot cli install <part>` takes it:
# dot-<part>-<version>.tar.gz, with the files of the part at its top, and print
# its path. Only files that git tracks go in. The version is the one in its
# dot-plugin.toml. The same files give the same bytes in any folder, at any time,
# with GNU tar and gzip of the same versions.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

die() {
  printf 'pack-part.sh: %s\n' "$1" >&2
  exit "${2:-1}"
}

# copy_tracked PLUGIN STAGE: the tracked files, each with plain modes.
copy_tracked() {
  local file mode
  git -C "$1" ls-files -z | while IFS= read -r -d '' file; do
    [[ -f "$1/$file" && ! -L "$1/$file" ]] || die "$file is not a plain file"
    mode=644
    [[ ! -x "$1/$file" ]] || mode=755
    mkdir -p "$2/$(dirname "$file")"
    install -m "$mode" "$1/$file" "$2/$file"
  done
}

# pack PART CHECKOUT VERSION FOLDER: make the archive, and print its path.
pack() {
  local name="dot-$1-$3.tar.gz" stage
  stage="$(mktemp -d "${TMPDIR:-/tmp}/pack-part.XXXXXX")"
  # shellcheck disable=SC2064 # the folder of now
  trap "rm -rf '${stage:?}'" EXIT
  copy_tracked "$2/plugins/$1" "$stage"
  [[ -f "$stage/dot-plugin.toml" ]] || die "git does not track plugins/$1 in $2"
  mkdir -p "$4"
  (cd "$stage" && TZ=UTC tar --sort=name --mtime='1970-01-01 00:00:00 UTC' --owner=0 --group=0 \
    --numeric-owner --mode=u=rwX,go=rX -cf - ./*) | gzip -n -9 >"$4/$name"
  printf '%s\n' "$4/$name"
}

main() {
  local part="${1:-}" from="$ROOT" out="dist" version
  [[ "$part" =~ ^[a-z]+$ ]] || die "usage: pack-part.sh <part> [--from <checkout>] [--output <folder>]" 2
  shift
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --from) from="${2:?}" ;;
      --output) out="${2:?}" ;;
      *) die "unknown option: $1" 2 ;;
    esac
    shift 2
  done
  [[ -f "$from/plugins/$part/dot-plugin.toml" ]] || die "no part $part in $from"
  version="$(sed -n 's/^version = "\([0-9.]*\)"$/\1/p' "$from/plugins/$part/dot-plugin.toml")"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "dot-plugin.toml has no version X.Y.Z"
  grep -q GNU <<<"$(tar --version 2>/dev/null)" || die "GNU tar is required"
  pack "$part" "$from" "$version" "$out"
}

main "$@"
