#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# zsh and fish keep what a tool's init prints and ask the tool again when the
# cache is stale. Every reason for that is tried by itself, with everything
# else older than the cache: a second reason would hide that the first one no
# longer works. test_bash_cached_eval.sh asks the same of bash.
set -uo pipefail

REPO_ROOT="${REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
FUNCTIONS="$H/.config/fish/functions"
mkdir -p "$WORK/one" "$WORK/two" "$FUNCTIONS" "$WORK/render"
cp "$REPO_ROOT"/defaults/dot_config/fish/functions/_cached_eval*.fish "$FUNCTIONS/"

# Two copies of one tool. Each notes that it ran.
for copy in one two; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/runs"\necho ":"\n' "$copy" "$WORK" >"$WORK/$copy/zztool"
  chmod +x "${WORK:?}/$copy/zztool"
done
: >"$WORK/config"

# runs SHELL [COPY]: what a new shell ran for `zztool <config>`, with that copy
# first on PATH.
runs() {
  local dir="$WORK/${2:-one}"
  : >"$WORK/runs"
  case "$1" in
    zsh) set -- "$ZSH_BIN" -f -i -c 'source "$HOME/.zshrc"; _cached_eval zztool zztool "$CONFIG"' ;;
    fish) set -- "$FISH_BIN" --no-config -c 'set -p fish_function_path $HOME/.config/fish/functions; _cached_eval zztool $CONFIG' ;;
  esac
  env -i HOME="$H" PATH="$dir:/usr/bin:/bin" TERM=dumb CONFIG="$WORK/config" "$@" >/dev/null 2>&1 </dev/null
  cat "$WORK/runs"
}

# all_older: the cache is from February, everything it depends on from January.
all_older() {
  touch -t 202602010000 "$H/.cache/$1/"zztool*
  touch -t 202601010000 "$WORK/one/zztool" "$WORK/two/zztool" "$WORK/config" "$FUNCTIONS/"*
  [[ ! -f "$H/.zshrc" ]] || touch -t 202601010000 "$H/.zshrc"
}

# each_reason SHELL CODE: CODE is the file that holds that shell's own code.
each_reason() {
  local shell="$1" code="$2" asked="one $WORK/config"
  test_start "${shell}_asks_the_tool_once"
  assert_equals "$asked" "$(runs "$shell")" "the first shell asks"
  all_older "$shell"
  assert_equals "" "$(runs "$shell")" "with nothing newer than the cache the next one does not"

  test_start "${shell}_asks_again_for_each_reason"
  touch -t 202603010000 "$WORK/one/zztool"
  assert_equals "$asked" "$(runs "$shell")" "the tool is newer"
  all_older "$shell"
  touch -t 202603010000 "$WORK/config"
  assert_equals "$asked" "$(runs "$shell")" "a file it reads is newer"
  all_older "$shell"
  touch -t 202603010000 "$code"
  assert_equals "$asked" "$(runs "$shell")" "the code that wrote the cache is newer"
  all_older "$shell"
  assert_equals "two $WORK/config" "$(runs "$shell" two)" "another copy of the tool comes first on PATH"
  all_older "$shell"
  assert_equals "" "$(runs "$shell" two)" "and that is kept"
}

if ! ZSH_BIN="$(command -v zsh)"; then
  test_start "zsh"
  test_skip "zsh is not installed"
elif ! command -v chezmoi >/dev/null 2>&1; then
  test_start "zsh"
  test_skip "chezmoi is not installed"
else
  : >"$WORK/chezmoi.toml"
  env -i HOME="$WORK/render" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT/defaults" \
    --persistent-state "$WORK/state.boltdb" execute-template \
    <"$REPO_ROOT/defaults/dot_config/zsh/dot_zshrc.tmpl" >"$H/.zshrc"
  each_reason zsh "$H/.zshrc"
fi
if ! FISH_BIN="$(command -v fish)"; then
  test_start "fish"
  test_skip "fish is not installed"
else
  each_reason fish "$FUNCTIONS/_cached_eval.fish"
fi

print_summary
