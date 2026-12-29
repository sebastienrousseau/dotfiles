#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# compare-release-builds.sh <folder> <folder>
#
# Two builds of one commit must hold the same files with the same bytes. Names
# every file that is in one folder only or that differs and, for an archive,
# the members that do. Exit 1 on any difference, 2 when there is nothing to
# compare.
# =============================================================================
set -euo pipefail

die() {
  printf 'compare-release-builds: %s\n' "$1" >&2
  exit 2
}

files() { (cd "$1" && find . -type f | LC_ALL=C sort); }

list_files() {
  files "$A" >"$WORK/a.list"
  files "$B" >"$WORK/b.list"
  [[ -s "$WORK/a.list" ]] || die "no files in $A"
}

# unpack <file> <folder>: what is inside, as far as this machine can tell.
unpack() {
  mkdir -p "$2"
  case "$1" in
    *.tar.gz) tar -xzf "$1" -C "$2" ;;
    *.zip) unzip -q "$1" -d "$2" ;;
    *.deb) dpkg-deb -R "$1" "$2" ;;
    *) return 1 ;;
  esac 2>/dev/null
}

# explain <name>: the members that differ, or that only the wrapping does.
explain() {
  local out="$WORK/$1"
  unpack "$A/$1" "$out/a" && unpack "$B/$1" "$out/b" || return 0
  if (cd "$out" && diff -rq a b); then
    echo "same members: the order, dates, modes or compression differ"
  fi | sed 's/^/    /'
}

# only_in_one, differing: name what is wrong; false if anything is.
only_in_one() {
  local name found=0
  while IFS= read -r name; do
    echo "only in one build: ${name#./}"
    found=1
  done < <(LC_ALL=C comm -3 "$WORK/a.list" "$WORK/b.list" | tr -d '\t')
  return "$found"
}

differing() {
  local name found=0
  while IFS= read -r name; do
    name="${name#./}"
    cmp -s "$A/$name" "$B/$name" && continue
    echo "differs: $name"
    explain "$name"
    found=1
  done < <(LC_ALL=C comm -12 "$WORK/a.list" "$WORK/b.list")
  return "$found"
}

main() {
  local rc=0
  [[ $# -eq 2 && -d "$1" && -d "$2" ]] || die "usage: compare-release-builds.sh <folder> <folder>"
  A="$(cd "$1" && pwd)"
  B="$(cd "$2" && pwd)"
  [[ "$A" != "$B" ]] || die "both are the same folder: $A"
  WORK="$(mktemp -d)"
  trap 'rm -rf "${WORK:?}"' EXIT
  list_files
  only_in_one || rc=1
  differing || rc=1
  [[ "$rc" -ne 0 ]] || echo "compare-release-builds: OK ($(wc -l <"$WORK/a.list" | tr -d ' ') files identical)"
  return "$rc"
}

main "$@"
