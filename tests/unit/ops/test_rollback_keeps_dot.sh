#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# An update of a mise install writes a new ~/.local/bin/dot and then removes the
# release that the old one starts. `dot doctor rollback` put the old one back:
# from then on there was no working dot, and so no way to undo the rollback.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"
source "$SCRIPT_DIR/../../framework/generations_fixture.sh"
new_home

TREES="$H/.local/share/mise/installs/github-sebastienrousseau-dotfiles"
LAUNCHER="$H/.local/bin/dot"
# release VERSION: a release that says its version.
release() {
  mkdir -p "$TREES/$1/bin" "$TREES/$1/defaults"
  echo defaults >"$TREES/$1/.chezmoiroot"
  printf '#!/bin/sh\necho "dot %s"\n' "$1" >"$TREES/$1/bin/dot"
  chmod 755 "${TREES:?}/$1/bin/dot"
}
# launcher VERSION: ~/.local/bin/dot as an apply of that release writes it.
launcher() { sed -e "s#{{ .chezmoi.sourceDir }}#$TREES/$1/defaults#" "$REPO_ROOT/defaults/dot_local/bin/executable_dot.tmpl"; }

release 9.9.1
release 9.9.2
mkdir -p "$H/.local/bin"
launcher 9.9.1 >"$LAUNCHER"
chmod 755 "${LAUNCHER:?}"
launcher 9.9.2 >"$WORK/new-launcher"
printf ' M .bashrc\n M .local/bin/dot\n' >"$WORK/status"
printf 'echo new >"$HOME/.bashrc"\ncat "%s" >"$HOME/.local/bin/dot"\n' "$WORK/new-launcher" >"$WORK/change.sh"
{
  printf '#!%s\n[[ "$1" != source-path ]] || { echo "%s/9.9.2/defaults"; exit; }\n' "$REAL_BASH" "$TREES"
  sed 1d "$WORK/stubs/chezmoi"
} >"$WORK/chezmoi.new"
cat "$WORK/chezmoi.new" >"$WORK/stubs/chezmoi"

test_start "a_rollback_leaves_a_dot_that_runs"
run "$APPLY"
assert_equals "dot 9.9.2" "$("$LAUNCHER")" "the update moved dot on"
rm -rf "${TREES:?}/9.9.1"
run "$ROLLBACK" --force
assert_equals 0 "$RC" "the rollback works"
assert_equals mine "$(cat "$H/.bashrc")" "the old file is back"
assert_equals "dot 9.9.2" "$("$LAUNCHER" 2>&1)" "dot still runs"
assert_equals 755 "$(mode_of "$LAUNCHER")" "with its permissions"
assert_contains "9.9.1, is not installed any more" "$OUT" "and it says which release is gone"

test_start "the_rollback_can_be_undone"
run "$ROLLBACK" rollback-to 1 --force
assert_equals 0 "$RC" "it can"
assert_equals new "$(cat "$H/.bashrc")" "the new file is back"
assert_equals "dot 9.9.2" "$("$LAUNCHER" 2>&1)" "and dot runs"

test_start "a_release_that_is_still_there_gets_its_dot_back"
release 9.9.1
launcher 9.9.1 >"$LAUNCHER"
run "$APPLY"
run "$ROLLBACK" --force
assert_equals "dot 9.9.1" "$("$LAUNCHER" 2>&1)" "the old dot"
assert_not_contains "not installed any more" "$OUT" "without a remark"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
