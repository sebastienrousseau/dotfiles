#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The colours ls gets: from dircolors, asked once, or from macOS's own names.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

LAYER="$REPO_ROOT/defaults/dot_config/shell/40-ls-colors.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-ls-colors.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
CACHE="$H/.cache/shell/dircolors.sh"
mkdir -p "$H/.config" "$WORK/tools" "$WORK/gnu" "$WORK/mac" "$WORK/brew"
for tool in dirname mkdir cat; do ln -s "$(type -P "$tool")" "$WORK/tools/$tool"; done
# dircolors: says which file it read, and counts its runs.
cat >"$WORK/gnu/dircolors" <<'EOF'
#!/bin/sh
echo "$*" >>"$HOME/runs"
echo "LS_COLORS='from ${2:+$(cat "$2")}'; export LS_COLORS"
EOF
cp "$WORK/gnu/dircolors" "$WORK/brew/gdircolors"
printf '#!/bin/sh\necho Darwin\n' >"$WORK/mac/uname"
printf '#!/bin/sh\necho Linux\n' >"$WORK/tools/uname"
chmod +x "${WORK:?}/gnu/dircolors" "${WORK:?}/brew/gdircolors" "${WORK:?}/mac/uname" "${WORK:?}/tools/uname"

# colours SHELL PATH: what ls would find in the environment, after the safety
# layer has set noclobber as in a real start.
colours() {
  env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$2:$WORK/tools" "$1" -c 'set -o noclobber; . "$1"
    echo "${LS_COLORS-unset}|${LSCOLORS-unset}|${CLICOLOR-unset}|$(command -v _dircolors_cached_eval)${_dircolors_cache:-}${_ls_blocks:-}"' _ "$LAYER" 2>&1
}
# Each colour of a kind of file, with a block only where it is reversed.
BLOCKS="pi=33:bd=01;33:cd=01;33:or=01;31:su=07;31:sg=07;33:tw=07;32:ow=07;34:st=07;34:"
shells=("$BASH")
! zsh="$(type -P zsh)" || shells+=("$zsh")
for sh in "${shells[@]}"; do
  name="${sh##*/}"
  rm -rf "${H:?}/.cache" "${H:?}/runs" "${H:?}/.config/dircolors"

  test_start "${name}_dircolors_is_asked_once"
  assert_equals "from :$BLOCKS|unset|unset|" "$(colours "$sh" "$WORK/gnu")" "its colours are used, and no helper is left"
  assert_equals "from :$BLOCKS|unset|unset|" "$(colours "$sh" "$WORK/gnu")" "in the next shell as well"
  assert_equals "-b" "$(cat "$H/runs")" "which does not run it again"

  test_start "${name}_own_colours_are_used_as_soon_as_they_change"
  echo mine >"$H/.config/dircolors"
  touch -t 202601010000 "$CACHE"
  assert_contains "from mine|" "$(colours "$sh" "$WORK/gnu")" "the own file is read"
  echo changed >"$H/.config/dircolors"
  touch -t 202601010000 "$CACHE"
  assert_contains "from changed|" "$(colours "$sh" "$WORK/gnu")" "after an edit, too"
  assert_equals "3" "$(grep -c . "$H/runs")" "with one run for each"

  test_start "${name}_an_empty_cache_is_made_again"
  : >"$CACHE"
  assert_contains "from changed|" "$(colours "$sh" "$WORK/gnu")" "one failure does not take the colours for good"

  test_start "${name}_macos_has_its_own_names"
  rm -rf "${H:?}/.cache"
  assert_equals "|ExFxCxDxBxDxDxGxGxCxCx|1|" "$(colours "$sh" "$WORK/mac")" "and an empty LS_COLORS for zsh's completion"
  assert_equals "from :$BLOCKS|ExFxCxDxBxDxDxGxGxCxCx|1|" "$(colours "$sh" "$WORK/mac:$WORK/brew")" "with GNU's from Homebrew"

  test_start "${name}_nothing_is_set_where_nothing_is_known"
  assert_equals "unset|unset|unset|" "$(colours "$sh" "$WORK/none")" "another system without dircolors"
done

test_start "no_name_is_drawn_on_a_block_of_another_colour"
if dircolors -b >"$WORK/real" 2>/dev/null; then
  mkdir -p "$WORK/open" && chmod 0777 "$WORK/open"
  shown="$(env -i HOME="$WORK/real-home" PATH="$PATH" TERM=xterm "$BASH" -c '. "$1"; ls -d --color=always "$2"' _ "$LAYER" "$WORK/open")"
  assert_contains $'\e[07;34m' "$shown" "a folder that everyone may write is its colour reversed"
else
  test_skip "no GNU dircolors here"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
