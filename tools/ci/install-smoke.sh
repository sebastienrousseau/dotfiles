#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# install-smoke.sh <archive> <version> [fixture]
#
# The release install smoke, on one host: unpack dot-<version>.tar.gz, run
# its `make smoke`, `make install` into an empty DESTDIR with PREFIX
# /usr/local, check the installed tree is exactly the fixture's
# (check-install-tree.sh, default tests/fixtures/install-tree.txt), run the
# installed dot, then `make uninstall` and check that no file or symlink is
# left in the staging tree (WP-B3.5).
# release-install-smoke.yml runs it on Ubuntu, macOS and Alpine.
# =============================================================================

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
archive="${1:-}"
version="${2:-}"
fixture="${3:-$here/../../tests/fixtures/install-tree.txt}"
if [[ ! -f "$archive" || -z "$version" ]]; then
  echo "usage: install-smoke.sh <archive> <version> [fixture]" >&2
  exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tar -xzf "$archive" -C "$work"
package="$work/dot-${version}"
root="$work/root"
prefix="$root/usr/local"

make -C "$package" smoke
make -C "$package" install PREFIX=/usr/local DESTDIR="$root"
bash "$here/check-install-tree.sh" "$prefix" "$fixture"

installed="$prefix/bin/dot"
[[ -L "$installed" ]]
CHEZMOI_SOURCE_DIR="$prefix/lib/dotfiles" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
  "$installed" version | grep -F ".dotfiles ${version}"
CHEZMOI_SOURCE_DIR="$prefix/lib/dotfiles" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 \
  "$installed" cli list --available --help >/dev/null

make -C "$package" uninstall PREFIX=/usr/local DESTDIR="$root"
left="$(cd "$prefix" && find . \( -type f -o -type l \) | sed 's|^\./||' | LC_ALL=C sort)"
if [[ -n "$left" ]]; then
  while IFS= read -r path; do printf 'left after uninstall: %s\n' "$path"; done <<<"$left"
  exit 1
fi
echo "install smoke: OK (dot ${version})"
