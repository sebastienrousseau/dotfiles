#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# check-install-tree.sh <prefix-root> [fixture]
#
# Compares what `make install` placed under <prefix-root> ($DESTDIR$PREFIX)
# with the fixture (default: tests/fixtures/install-tree.txt): every file and
# symlink outside the program tree lib/dotfiles/, and the program tree's
# top-level entries, directories with a trailing slash. A missing or an extra
# path fails, each named (WP-B3.4, F21). Fixture lines starting with # and
# blank lines are ignored.
#
# Exit codes: 0 the tree matches, 1 it does not, 2 bad usage.
# =============================================================================

set -euo pipefail

root="${1:-}"
fixture="${2:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/tests/fixtures/install-tree.txt}"
if [[ -z "$root" || ! -d "$root" || ! -f "$fixture" ]]; then
  echo "usage: check-install-tree.sh <prefix-root> [fixture]" >&2
  exit 2
fi

# actual: the installed paths, relative to the prefix, sorted. `set -e` is off
# inside $(...), hence each `|| exit`: a list that broke off is never a match.
actual() {
  (
    cd "$root" || exit 2
    find . \( -type f -o -type l \) ! -path './lib/dotfiles/*' | sed 's|^\./||' || exit 2
    if [[ -d lib/dotfiles ]]; then
      find lib/dotfiles -mindepth 1 -maxdepth 1 -type d | sed 's|$|/|' || exit 2
      find lib/dotfiles -mindepth 1 -maxdepth 1 ! -type d || exit 2
    fi
  ) | LC_ALL=C sort
}

want="$(grep -v -E '^(#|$)' "$fixture" | LC_ALL=C sort)"
have="$(actual)" || {
  echo "check-install-tree: the files under $root could not all be listed, so the check is not complete" >&2
  exit 2
}
missing="$(LC_ALL=C comm -23 <(printf '%s\n' "$want") <(printf '%s\n' "$have"))"
extra="$(LC_ALL=C comm -13 <(printf '%s\n' "$want") <(printf '%s\n' "$have"))"

# report LABEL LINES: one "LABEL: path" line per path.
report() {
  local path
  while IFS= read -r path; do
    [[ -z "$path" ]] || printf '%s: %s\n' "$1" "$path"
  done <<<"$2"
}
report missing "$missing"
report extra "$extra"
if [[ -n "$missing" || -n "$extra" ]]; then
  echo "install tree differs from $fixture" >&2
  exit 1
fi
echo "install tree matches $fixture ($(wc -l <<<"$have" | tr -d ' ') paths)"
