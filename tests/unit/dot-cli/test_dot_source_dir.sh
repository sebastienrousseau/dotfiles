#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Where bin/dot finds its source tree: beside the file its links end at, one
# or two levels up, then $CHEZMOI_SOURCE_DIR, ~/.dotfiles, chezmoi's own
# folder and a checkout in the current directory. Each tree here has a
# lib/dot/ui.sh that names itself and ends the run.
# shellcheck disable=SC1091

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-source-dir.XXXXXX")" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

tree() { # <dir>: a source tree whose ui.sh prints <dir>
  mkdir -p "$1/lib/dot"
  # shellcheck disable=SC2016 # expanded by the ui.sh it writes
  printf 'printf "%%s\\n" "${BASH_SOURCE[0]%%/lib/dot/ui.sh}"; exit 0\n' >"$1/lib/dot/ui.sh"
}
# found <dot> [VAR=value...]: the tree that <dot> loads, from $WORK/cwd.
found() {
  local dot="$1"
  shift
  (cd "$WORK/cwd" && env -i PATH="$PATH" HOME="$WORK/none" "$@" "${BASH:-bash}" "$dot" version 2>/dev/null)
}
mkdir -p "$WORK/cwd" "$WORK/alone" "$WORK/links/deep"
trace_copy "$REPO_ROOT/bin/dot" "$WORK/alone/dot"

for d in repo repo-env home/.dotfiles chez/.local/share/chezmoi both/.dotfiles both/.local/share/chezmoi; do
  tree "$WORK/$d"
done
mkdir -p "$WORK/repo/bin" "$WORK/repo/dot_local/bin" "$WORK/deep"
trace_copy "$REPO_ROOT/bin/dot" "$WORK/repo/bin/dot"
trace_copy "$REPO_ROOT/bin/dot" "$WORK/repo/dot_local/bin/executable_dot"

test_start "finds_the_checkout_one_or_two_levels_up"
assert_equals "$WORK/repo" "$(found "$WORK/repo/bin/dot" CHEZMOI_SOURCE_DIR="$WORK/repo-env")" "bin/dot, before the environment"
assert_equals "$WORK/repo" "$(found "$WORK/repo/dot_local/bin/executable_dot")" "the old dot_local/bin place"

test_start "follows_absolute_and_relative_links"
ln -s "$WORK/repo/bin/dot" "$WORK/links/abs"
ln -s ../abs "$WORK/links/deep/rel"
assert_equals "$WORK/repo" "$(found "$WORK/links/abs")" "an absolute link"
assert_equals "$WORK/repo" "$(found "$WORK/links/deep/rel")" "a relative link to a link"

ln -s "$WORK/repo/bin" "$WORK/links/bin"
assert_equals "$WORK/repo" "$(found "$WORK/links/bin/dot")" "a link to the folder it is in"

test_start "a_search_path_of_cd_changes_nothing"
assert_equals "$WORK/repo" "$(cd "$WORK/repo" && env -i PATH="$PATH" HOME="$WORK/none" CDPATH="$WORK/repo" "${BASH:-bash}" bin/dot version 2>/dev/null)" "with CDPATH set"

test_start "falls_back_in_order"
assert_equals "$WORK/repo-env" \
  "$(found "$WORK/alone/dot" CHEZMOI_SOURCE_DIR="$WORK/repo-env" HOME="$WORK/home")" "CHEZMOI_SOURCE_DIR first"
assert_equals "$WORK/home/.dotfiles" \
  "$(found "$WORK/alone/dot" CHEZMOI_SOURCE_DIR="$WORK/gone" HOME="$WORK/home")" "the home checkout when it is gone"
assert_equals "$WORK/both/.dotfiles" "$(found "$WORK/alone/dot" HOME="$WORK/both")" "the home checkout before chezmoi's folder"
assert_equals "$WORK/chez/.local/share/chezmoi" "$(found "$WORK/alone/dot" HOME="$WORK/chez")" "chezmoi's folder"

test_start "takes_the_current_directory_only_when_it_is_the_project"
tree "$WORK/cwd"
printf '{ "name": "other" }\n' >"$WORK/cwd/package.json"
assert_not_equals "$WORK/cwd" "$(found "$WORK/alone/dot")" "another project is not used"
printf '{ "name": "dotfiles" }\n' >"$WORK/cwd/package.json"
assert_equals "$WORK/cwd" "$(found "$WORK/alone/dot")" "a dotfiles checkout is"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
