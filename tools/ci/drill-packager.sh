#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# drill-packager.sh --list
# drill-packager.sh <system> <version> [dot-X.Y.Z.tar.gz]
#
# Follow docs/packaging.md to the letter. Each of its `sh` blocks has a comment
# above it, `<!-- drill: <system> -->`: run those of <system>, in order, in one
# bash, from a fresh copy of this repository with the archive beside its
# README.md, and fail at the first command that does. `all` marks the blocks
# every system starts with; `skip, <why>` one that is not run here.
# --list prints the systems, and fails on a block with no comment.
# DOT_PACKAGING_DOC names another document. The commands install packages: run
# this in CI or in a container.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DOC="${DOT_PACKAGING_DOC:-$ROOT/docs/packaging.md}"

die() {
  printf 'drill-packager: %s\n' "$1" >&2
  exit "${2:-1}"
}

# blocks <system>: the commands of its blocks, those for `all` included; with
# no argument, the system of every block.
blocks() {
  awk -v want="${1:-}" '
    /^<!-- drill: .* -->$/ {
      mark = $0
      sub(/^<!-- drill: /, "", mark)
      sub(/ -->$/, "", mark)
      next
    }
    /^```sh$/ {
      if (mark == "" || mark ~ /^skip,? *$/) {
        printf "line %d: no drill comment, or a skip without a reason\n", NR > "/dev/stderr"
        exit (bad = 1)
      }
      if (want == "") print mark
      on = (want != "" && (mark == want || mark == "all"))
      mark = ""
      next
    }
    /^```/ { on = 0 }
    on
    /[^ ]/ { mark = "" }
    END { exit bad }
  ' "$DOC"
}

# systems: each once, in the order of the document.
systems() { blocks | awk '$0 != "all" && !/^skip/ && !seen[$0]++'; }

# unpack <folder>: the archive on stdin. A Mac's tar leaves at the end mark, and
# the tar that still fills its last block would fail: read what is left.
unpack() { tar -xf - -C "$1" && cat >/dev/null; }

# copy_source <folder>: the files of this repository, without its history.
copy_source() {
  local file
  if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    git -C "$ROOT" ls-files -z | (cd "$ROOT" && while IFS= read -r -d '' file; do
      [[ ! -e "$file" && ! -L "$file" ]] || printf '%s\0' "$file"
    done | tar --null -T - -cf -) | unpack "$1"
  else
    (cd "$ROOT" && tar --exclude=./.git -cf - .) | unpack "$1"
  fi
}

# script <system> <version>: what to run. A container's root has no sudo.
script() {
  command -v sudo >/dev/null 2>&1 || echo 'sudo() { "$@"; }'
  blocks all
  echo "version=$2"
  blocks "$1" | awk -v skip="$(blocks all | wc -l)" 'NR > skip'
}

# drill <system> <version> [archive]
drill() {
  local git_dir
  work="$(mktemp -d)" # not local: the trap runs after the function returns
  trap 'rm -rf "${work:?}"' EXIT
  mkdir "$work/source"
  copy_source "$work/source"
  [[ $# -eq 2 ]] || cp "$3" "$work/source/"
  script "$1" "$2" >"$work/commands.sh"
  # The copy has no history of its own; `git tag -v` needs the tag.
  if [[ "$1" == release ]]; then
    git_dir="$(git -C "$ROOT" rev-parse --absolute-git-dir)"
    export GIT_DIR="$git_dir"
  fi
  echo "drill-packager: $1"
  (cd "$work/source" && bash -euxo pipefail "$work/commands.sh") || die "$1: a command of ${DOC##*/} failed"
  echo "drill-packager: $1: OK"
}

main() {
  local list
  list="$(systems)"
  if [[ "$*" == --list ]]; then
    printf '%s\n' "$list"
    return 0
  fi
  [[ $# -ge 2 && $# -le 3 && "$2" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: drill-packager.sh <system> <version> [archive]" 2
  grep -qxF -- "$1" <<<"$list" || die "$DOC has no commands for '$1'" 2
  [[ $# -eq 2 || -f "$3" ]] || die "no such file: $3" 2
  drill "$@"
}

main "$@"
