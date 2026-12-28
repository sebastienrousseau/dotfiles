#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# dirhistory in bash and zsh, which count arrays from 0 and from 1: it lists
# the folders that were left, and the number typed leads to the one it stands
# for. cd.aliases.sh and cd-history.aliases.sh each define it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases/cd"
WORK="$(mktemp -d -t dot-cdhistory.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home" "$WORK/one" "$WORK/two words" "$WORK/three"

# history_of SHELL FILE ANSWER: leave one, "two words" and three for home, run
# dirhistory with ANSWER typed, and print where that led; sets OUT.
history_of() {
  OUT="$(cd "$WORK/one" && printf '%s\n' "$3" | HOME="$WORK/home" AUTO_LIST_AFTER_CD=false "$1" -c '
    . "$1/cd.aliases.sh"
    . "$1/$2"
    cd_with_history "$3/two words"; cd_with_history "$3/three"; cd_with_history "$3/home"
    dirhistory
    echo
    echo "now in $PWD"' _ "$ALIASES" "$2" "$WORK" 2>&1 | sed "s|$WORK/||g")"
}

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); else echo "  (skip) zsh is not installed"; fi
for shell in "${shells[@]}"; do
  for file in cd.aliases.sh cd-history.aliases.sh; do
    test_start "dirhistory_${shell}_${file%%.*}"
    history_of "$shell" "$file" 1
    assert_contains "Recent directories:
0: three
1: two words
2: one
" "$OUT" "the last one left comes first"
    assert_equals "now in two words" "$(tail -n 1 <<<"$OUT")" "1 leads to the folder shown as 1"
    history_of "$shell" "$file" 0
    assert_equals "now in three" "$(tail -n 1 <<<"$OUT")" "0 to the first"
    history_of "$shell" "$file" 2
    assert_equals "now in one" "$(tail -n 1 <<<"$OUT")" "2 to the last"
    for answer in 3 x "" 08; do
      history_of "$shell" "$file" "$answer"
      assert_equals "now in home" "$(tail -n 1 <<<"$OUT")" "'$answer' stays here"
      assert_not_contains "$file" "$OUT" "without an error"
    done
  done

  test_start "dirhistory_${shell}_without_a_history"
  OUT="$(HOME="$WORK/home" "$shell" -c '. "$1/cd.aliases.sh"; dirhistory' _ "$ALIASES" </dev/null 2>&1)"
  assert_equals "No directory history found." "$OUT" "says so"
done

print_summary
