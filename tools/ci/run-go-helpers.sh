#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# run-go-helpers.sh <dot-helpers-X.Y.Z-os-arch.tar.gz> <X.Y.Z>
#
# On the system the archive is for: unpack it, check that the licence texts are
# there, and start each program, which must report the version. An archive for
# Windows holds two, the others all four.
# =============================================================================
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
archive="${1:-}"
version="${2:-}"
if [[ ! -f "$archive" || -z "$version" ]]; then
  echo "usage: run-go-helpers.sh <archive> <version>" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
# From standard input: Windows' tar reads C:\ in a name as a remote host.
tar -xzf - -C "$work" <"$archive"
for file in LICENSE-APACHE LICENSE-MIT THIRD-PARTY-LICENSES.txt; do
  [[ -s "$work/$file" ]] || {
    echo "run-go-helpers: no $file in $archive" >&2
    exit 1
  }
done
suffix=""
programs=(dot-ai-tui dot-mcp dot-policy dot-ui)
if [[ "$archive" == *-windows-* ]]; then
  suffix=".exe"
  programs=(dot-mcp dot-policy)
fi
for program in "${programs[@]}"; do
  bash "$here/check-route-version.sh" "$program" "$version" "$work/$program$suffix" --version
done
echo "run-go-helpers: OK (${archive##*/})"
