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

main() {
  local part="${1:-}" archive="${2:-}" tests="$ROOT" dot="$ROOT" work tree said file failed=0 count=0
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
  tree="$work/dot"
  git clone -q --no-hardlinks "$dot" "$tree"
  rm -rf "${tree:?}/plugins/$part"
  mkdir "$tree/plugins/$part"
  tar -xzf "$archive" -C "$tree/plugins/$part"

  said="$(at_home "$tree" bash "$tree/bin/dot" "$part" --version)"
  [[ "$said" == "dot-$part "* ]] || die "dot $part --version says '$said'"
  own_tests "$tests" "$part" >"$work/list"
  while IFS= read -r file; do
    mkdir -p "$(dirname "$tree/$file")"
    cp -p "$tests/$file" "$tree/$file"
    run_test "$tree" "$file" || failed=$((failed + 1))
    count=$((count + 1))
  done <"$work/list"
  ((count > 0)) || die "no test names this part alone"
  echo "try-part: $part: $count test files, $failed failed"
  ((failed == 0))
}

main "$@"
