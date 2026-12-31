#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2030,SC2031,SC2329
# proofs/Dotfiles/Caches.lean says which files `dot shell clean` removes, and
# what `dot shell update` leaves. Here the real functions do it in a
# cache folder of this test, with an rm that can be made to refuse.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

CACHE="$WORK/cache"
export XDG_CACHE_HOME="$CACHE" HOME="$SANDBOX_HOME" NO_COLOR=1
mkdir -p "$WORK/src/plugins/shell/libexec"
# shellcheck disable=SC2016 # the script expands it
printf 'echo fresh >"$XDG_CACHE_HOME/zsh/made-init.zsh"\n' >"$WORK/src/plugins/shell/libexec/prewarm.sh"

source "$REPO_ROOT/plugins/shell/libexec/shell.sh"
set +e
SOURCE="$WORK/src"
resolve_source_dir() { printf '%s' "$SOURCE"; }
refuses=no
rm() {
  [[ "$refuses" == no ]] || return 1
  command rm "$@"
}

folders() {
  refuses=no
  command rm -rf "${CACHE:?}"
  mkdir -p "$CACHE/zsh" "$CACHE/bash" "$CACHE/fish" "$CACHE/nushell"
}

cache_row() {
  local file="$CACHE/$2/$3" stays=no ok=yes made=no
  folders
  case "$4" in
    file) echo old >"$file" ;;
    folder) mkdir "$file" && echo mine >"$file/in" ;;
    link) ln -s "$WORK/nowhere" "$file" ;;
  esac
  refuses="$5"
  # In a subshell with errexit, as the command runs it.
  if [[ "$1" == clean ]]; then
    (set -e && cmd_clean_cache) >"$WORK/out" 2>&1
  else
    (set -e && cmd_prewarm) >"$WORK/out" 2>&1
  fi || ok=no
  [[ "$ok:$(cat "$WORK/out")" != no:*Cleared* ]] || ok="no, and yet it says so"
  [[ ! -e "$file" && ! -L "$file" ]] || stays=yes
  [[ ! -e "$CACHE/zsh/made-init.zsh" ]] || made=yes
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$stays" "$ok" "$made"
}
test_start "only_the_caches_of_the_tools_are_cleared"
proof_replay caches-clear cache_row

test_start "a_cache_folder_that_is_a_link_is_cleared_too"
folders
mv "$CACHE/zsh" "$WORK/elsewhere" && ln -s "$WORK/elsewhere" "$CACHE/zsh"
echo old >"$CACHE/zsh/fzf-init.zsh"
cmd_prewarm >/dev/null 2>&1
assert_equals "made-init.zsh" "$(ls "$WORK/elsewhere")" "only this run's is in it"

test_start "caches_that_nobody_writes_again_are_not_said_to_be"
folders
SOURCE=""
assert_contains "at its next start" "$(cmd_prewarm 2>&1)" "it says who writes them"

test_start "a_prewarm_that_fails_fails_the_command"
SOURCE="$WORK/src"
echo 'exit 3' >"$WORK/src/plugins/shell/libexec/prewarm.sh"
rc=0
(cmd_prewarm) >/dev/null 2>&1 || rc=$?
assert_equals "3" "$rc" "with its status"

print_summary
