#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A part reaches another one by command (dot_ask), so any part can be left
# out (P2.11): dot with one part taken away still starts every other one, and
# says of the missing one that it is no command. And the machine-readable
# answers that the parts ask each other for keep their form.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-parts.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1 DOTFILES_NO_TUI=1
unset XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_HOME CHEZMOI_SOURCE_DIR DOTFILES_DIR DOT_SDK
mkdir -p "$HOME"
# dot session needs a terminal runtime, and a computer may have none.
mkdir -p "${WORK:?}/bin"
printf '#!/bin/sh\nexit 0\n' >"${WORK:?}/bin/tmux"
chmod +x "${WORK:?}/bin/tmux"
export PATH="$WORK/bin:$PATH"

# tree_without PART: a dotfiles tree in $WORK/PART that has every part but it.
tree_without() {
  local dir="$WORK/$1" part
  mkdir -p "$dir/plugins" "$dir/bin" "$dir/lib"
  cp "$REPO_ROOT/bin/dot" "$dir/bin/"
  cp -R "$REPO_ROOT/lib/dot" "$dir/lib/"
  cp "$REPO_ROOT/.chezmoiroot" "$dir/"
  ln -s "$REPO_ROOT/defaults" "$REPO_ROOT/scripts" "$REPO_ROOT/schemas" "$dir/"
  for part in "$REPO_ROOT"/plugins/*/; do
    part="${part%/}"
    [[ "${part##*/}" == "$1" ]] || cp -R "$part" "$dir/plugins/"
  done
}

# answers PART WORDS...: what dot says in the tree without PART.
answers() {
  local tree="$WORK/$1"
  shift
  OUT="$(DOTFILES_DIR="$tree" bash "$tree/bin/dot" "$@" 2>&1 </dev/null)"
  RC=$?
}

test_start "an_alias_is_four_columns"
rows="$(bash "$REPO_ROOT/bin/dot" shell alias list --tsv)"
assert_equals "" "$(awk -F'\t' 'NF != 4 || $4 !~ /^[0-9]+$/' <<<"$rows" | head -3)" "name, value, file and line in every row"
assert_true "[[ $(grep -c '' <<<"$rows") -gt 100 ]]" "of every alias"

test_start "the_agents_without_a_hook_are_named"
mkdir -p "$HOME/.codex"
assert_equals "codex" "$(bash "$REPO_ROOT/bin/dot" cli hook status --unwired)" "one a line"
assert_equals "" "$(bash "$REPO_ROOT/bin/dot" cli hook status --broken)" "and none whose hook calls a dot that is gone"
rmdir "$HOME/.codex"

test_start "without_the_shell_part"
tree_without shell
answers shell shell status
assert_equals 127 "$RC" "dot shell is no command"
answers shell doctor conflict list
assert_equals 1 "$RC" "the conflicts cannot be read"
assert_contains "dot shell alias list says why" "$OUT" "and it says whom it asked"
answers shell theme list
assert_equals 0 "$RC" "dot theme works"

test_start "without_the_theme_part"
tree_without theme
answers theme theme list
assert_equals 127 "$RC" "dot theme is no command"
answers theme shell alias list --tsv
assert_equals 0 "$RC" "dot shell works"

test_start "without_the_ai_part"
tree_without ai
answers ai ai list
assert_equals 127 "$RC" "dot ai is no command"
answers ai session list
assert_equals 0 "$RC" "dot session works"

test_start "without_the_doctor_part"
tree_without doctor
answers doctor doctor status
assert_equals 127 "$RC" "dot doctor is no command"
answers doctor system show
assert_equals 0 "$RC" "dot system works"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
