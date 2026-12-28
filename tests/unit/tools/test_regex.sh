#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# regex: what it prints and exits with for a string, a file and stdin, with
# each option, and for each refusal.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/regex.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK"
unset GREP_COLORS GREP_COLOR
printf 'Error 1\nok 2\nError 3\n' >"$WORK/log"
: >"$WORK/empty"

# regex STDIN ARGS...: its exit status and output, in GOT.
regex() {
  local text="$1" out rc=0
  shift
  out="$(printf '%s' "$text" | "${BASH:-bash}" "$REPO_ROOT/defaults/dot_local/bin/executable_regex" "$@" 2>&1)" || rc=$?
  GOT="$rc $out"
}

test_start "regex_prints_the_lines_that_match"
regex "" --no-color '[0-9]+' 'abc123def'
assert_equals $'0 Pattern: [0-9]+\n---\nabc123def\n---\nPattern matches' "$GOT" "a string"
regex "" --no-color -f '^Error' "$WORK/log"
assert_equals $'0 Pattern: ^Error\n---\nError 1\nError 3\n---\nPattern matches' "$GOT" "only those lines of a file"
regex $'one\ntwo' --no-color 'w'
assert_equals $'0 Pattern: w\n---\ntwo\n---\nPattern matches' "$GOT" "stdin without a string"
regex "stdin" --no-color 'a b' a b
assert_equals $'0 Pattern: a b\n---\na b\n---\nPattern matches' "$GOT" "several words are one string, and win over stdin"
regex "" --no-color '^-n$' -n
assert_equals $'0 Pattern: ^-n$\n---\n-n\n---\nPattern matches' "$GOT" "a string that looks like an option of echo"

test_start "regex_says_when_nothing_matches"
regex "" --no-color x $'one\ntwo'
assert_equals $'1 Pattern: x\n---\none\ntwo\n---\nPattern does not match' "$GOT" "with the whole input"
regex "" -g x 'one'
assert_equals $'1 Pattern: x\n---\nNo matches found' "$GOT" "with --global"
regex "" x
assert_equals $'1 Pattern: x\n---\n\n---\nPattern does not match' "$GOT" "for empty stdin"
regex "" -f x "$WORK/empty"
assert_equals $'1 Pattern: x\n---\n\n---\nPattern does not match' "$GOT" "for an empty file"

test_start "regex_global_prints_and_counts_each_match"
for option in -g --global; do
  regex "" --no-color "$option" '[0-9]+' 'a1b22 c333'
  assert_equals $'0 Pattern: [0-9]+\n---\n1\n22\n333\n---\nFound 3 match(es)' "$GOT" "$option"
done
mkdir -p "$WORK/bin"
printf '#!/bin/sh\ncat >/dev/null\necho "       3"\n' >"$WORK/bin/wc"
chmod +x "${WORK:?}/bin/wc"
PATH="$WORK/bin:$PATH" regex "" --no-color -g '[0-9]' '1 2 3'
assert_contains "Found 3 match(es)" "$GOT" "where wc pads its number, as on macOS"

test_start "regex_ignores_case_when_asked"
regex "" --no-color 'error' 'ERROR'
assert_equals "1" "${GOT%% *}" "not by default"
for option in -i --ignore; do
  regex "" --no-color "$option" 'error' 'ERROR'
  assert_equals $'0 Pattern: error\n---\nERROR\n---\nPattern matches' "$GOT" "$option"
  regex "" --no-color -g "$option" 'e' 'Ee'
  assert_equals $'0 Pattern: e\n---\nE\ne\n---\nFound 2 match(es)' "$GOT" "$option with --global"
done

test_start "regex_colours_unless_told_not_to"
esc=$'\033['
for option in "" --color -c; do
  regex "" ${option:+"$option"} b abc
  assert_contains "$esc" "$GOT" "'$option' colours a line"
  regex "" -g ${option:+"$option"} b abc
  assert_contains "$esc" "$GOT" "'$option' colours a match"
done
regex "" --no-color -g b abc
assert_not_contains "$esc" "$GOT" "--no-color does not"

test_start "regex_refuses"
regex "" -f x "$WORK/missing"
assert_equals "1 Error: File required for -f mode" "$GOT" "a file that is not there"
regex "text" --file x
assert_equals "1 Error: File required for -f mode" "$GOT" "--file without one"
regex "" --bogus x y
assert_equals "1 Unknown option: --bogus" "${GOT%%$'\n'*}" "an unknown option"
assert_contains "Usage: regex" "$GOT" "with the usage"
regex "text"
assert_equals "1 Usage: regex [OPTIONS] <pattern> [string|file]" "${GOT%%$'\n'*}" "no pattern"
for option in -h --help; do
  regex "" "$option"
  assert_equals "0 Usage: regex [OPTIONS] <pattern> [string|file]" "${GOT%%$'\n'*}" "$option is no failure"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
