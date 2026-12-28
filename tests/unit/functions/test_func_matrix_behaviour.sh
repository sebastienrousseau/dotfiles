#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# matrix in bash and zsh: what cmatrix is called with, and what the shell
# fallback draws.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

MATRIX="$REPO_ROOT/defaults/.chezmoitemplates/functions/interactive/matrix.sh"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
mkdir -p "$SANDBOX/native" "$SANDBOX/fallback"

# stub <folder> <tool> <body>
stub() {
  printf '#!/bin/bash\n%s\n' "$3" >"${SANDBOX:?}/$1/$2"
  chmod +x "${SANDBOX:?}/$1/$2"
}
stub native cmatrix 'echo "args: $*"; exit 7'
stub fallback tput ':'
stub fallback clear ':'
stub fallback sleep 'echo "$1" >>"$SLEPT"'
# One known drop, falling twice, instead of the endless random stream.
stub fallback awk 'printf "24 80 5 3\n24 80 9 3\n" | /usr/bin/awk "$@"; exit 0'
ln -s "$(command -v bash)" "$SANDBOX/fallback/bash"

# run_matrix <shell> <native|fallback> <args...>
run_matrix() {
  local sh="$1" mode="$2"
  shift 2
  # shellcheck disable=SC2016
  env -i PATH="$SANDBOX/$mode" COLUMNS=80 LINES=24 LC_ALL=C SLEPT="${SLEPT:-$SANDBOX/slept}" \
    "$(command -v timeout)" 5 "$(command -v "$sh")" -c '. "$1"; shift; matrix "$@"; echo "rc=$?"' _ "$MATRIX" "$@" 2>/dev/null
}

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); fi

# arguments | what cmatrix gets
native="|-b -C green
--color red|-b -C red
--color purple|-b -C magenta
--color teal|-b
--slow --color blue|-b -u 8 -C blue
--slow --fast|-b -u 2 -C green
--rainbow --color red|-b -r
--color|-b -C green"

for sh in "${shells[@]}"; do
  while IFS='|' read -r args expected; do
    test_start "native_${sh}_${args// /_}"
    # shellcheck disable=SC2086
    out="$(run_matrix "$sh" native $args)"
    assert_contains "args: $expected
" "$out" "matrix $args"
    assert_contains "rc=7" "$out" "matrix $args returns the exit code of cmatrix"
  done <<<"$native"

  test_start "unknown_option_${sh}"
  assert_equals "rc=1" "$(run_matrix "$sh" native --zz)" "an unknown option is refused"

  test_start "fallback_${sh}_color"
  assert_contains $'\033[38;5;196m' "$(run_matrix "$sh" fallback --color red)" "the drop has the color"

  test_start "fallback_${sh}_default"
  assert_contains $'\033[38;5;46m' "$(run_matrix "$sh" fallback --color teal)" "an unknown color is green"
done

# The shell draws from 0 to 63 for 32 letters; the rest are no letter.
test_start "fallback_draws_only_letters"
for column in 0 999; do
  stub fallback awk "printf '24 80 5 3\n24 80 9 $column\n24 80 7 3\n' | /usr/bin/awk \"\$@\"; exit 0"
  out="$(run_matrix bash fallback)"
  assert_contains "[1;5H" "$out" "a letter falls"
  assert_not_contains "[1;9H" "$out" "number $column is no letter and draws nothing"
done
stub fallback awk 'printf "24 80 5 3\n24 80 9 3\n" | /usr/bin/awk "$@"; exit 0'

test_start "fallback_speed"
speeds=""
for flag in "" --slow --fast; do
  # A file for each run: the one before may still be on its last pause.
  # shellcheck disable=SC2086
  SLEPT="$SANDBOX/slept$flag" run_matrix bash fallback $flag >/dev/null
  speeds+="$(head -n 1 "$SANDBOX/slept$flag") "
done
assert_equals "0.04 0.08 0.02 " "$speeds" "the pause follows the speed"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
