#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# try-part.sh <part> <archive> [--tests <checkout>] [--dot <checkout>]
#
# Does a packed part work in a dot that does not have it? It is put into a copy of
# <dot> without that part, where its command must answer, and then the tests of
# <tests> that name this part and no other run against it.
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

die() {
  printf 'try-part.sh: %s\n' "$1" >&2
  exit "${2:-1}"
}

# own_tests CHECKOUT PART: its tests that name files of that part and no other.
own_tests() {
  local file
  (cd "$1" && git ls-files 'tests/**/test_*.sh') | while IFS= read -r file; do
    grep -q "plugins/$2/" "$1/$file" || continue
    grep -oE 'plugins/[a-z]+' "$1/$file" | grep -qvx "plugins/$2" || printf '%s\n' "$file"
  done
}

# at_home TREE COMMAND...: run it as the test runner of TREE would: with a home of
# its own, beside TREE, and with the caches and tools of the real one.
at_home() (
  local name
  for name in git_env mise_env home_env; do
    # shellcheck source=/dev/null
    source "$1/tests/framework/$name.sh"
  done
  dot_test_home_keep_caches
  dot_test_home_leave_session
  dot_test_home_use "${1%/*}/home"
  unset REPO_ROOT DOTFILES_DIR
  exec "${@:2}"
)

# run_test TREE FILE: 0 when it passed, whatever way it says so.
run_test() {
  local out rc=0
  out="$(cd "$1" && at_home "$1" bash "$2" 2>&1 </dev/null)" || rc=$?
  if [[ "$rc" != 0 ]] || grep -qE '^RESULTS:[0-9]+:[0-9]+:[1-9]' <<<"$out"; then
    printf '%s\n' "$out" | tail -n 40
    echo "FAIL $2"
    return 1
  fi
  echo "ok   $2"
}

# dot_with PART ARCHIVE CHECKOUT TREE: a copy of CHECKOUT at TREE, whose PART is
# the one in ARCHIVE. Its command must answer.
dot_with() {
  local said
  git clone -q --no-hardlinks "$3" "$4"
  rm -rf "${4:?}/plugins/$1"
  mkdir "$4/plugins/$1"
  tar -xzf "$2" -C "$4/plugins/$1"
  said="$(at_home "$4" bash "$4/bin/dot" "$1" --version)"
  [[ "$said" == "dot-$1 "* ]] || die "dot $1 --version says '$said'"
}

# run_tests PART CHECKOUT TREE: the part's own tests of CHECKOUT, in TREE.
run_tests() {
  local file failed=0 count=0
  own_tests "$2" "$1" >"$3.list"
  while IFS= read -r file; do
    mkdir -p "$(dirname "$3/$file")"
    cp -p "$2/$file" "$3/$file"
    run_test "$3" "$file" || failed=$((failed + 1))
    count=$((count + 1))
  done <"$3.list"
  ((count > 0)) || die "no test names this part alone"
  echo "try-part: $1: $count test files, $failed failed"
  ((failed == 0))
}

main() {
  local part="${1:-}" archive="${2:-}" tests="$ROOT" dot="$ROOT" work
  [[ "$part" =~ ^[a-z]+$ && -f "$archive" ]] ||
    die "usage: try-part.sh <part> <archive> [--tests <checkout>] [--dot <checkout>]" 2
  shift 2
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --tests) tests="$(cd "${2:?}" && pwd)" ;;
      --dot) dot="$(cd "${2:?}" && pwd)" ;;
      *) die "unknown option: $1" 2 ;;
    esac
    shift 2
  done
  work="$(mktemp -d "${TMPDIR:-/tmp}/try-part.XXXXXX")"
  # shellcheck disable=SC2064 # the folder of now
  trap "rm -rf '${work:?}'" EXIT
  dot_with "$part" "$archive" "$dot" "$work/dot"
  run_tests "$part" "$tests" "$work/dot"
}

main "$@"
