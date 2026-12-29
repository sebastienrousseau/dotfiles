#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# install/migrate/link-standards.sh: the Gemini CLI and Antigravity global
# GEMINI.md files link to ~/Code/GEMINI.md, unless edited in place.
# ~/Code's own standard files are left alone: they are plain copies (D1).
# The script never fails an apply.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

LINK="$REPO_ROOT/install/migrate/link-standards.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
N=0

# fresh: a ~/Code holding copies of AGENTS.md and GEMINI.md, and a home
# with ~/.gemini/config.
fresh() {
  N=$((N + 1))
  CODE="$WORK/c$N/Code"
  HOME_SANDBOX="$WORK/c$N/home"
  mkdir -p "$CODE" "$HOME_SANDBOX/.gemini/config"
  printf 'released AGENTS\n' >"$CODE/AGENTS.md"
  printf 'released GEMINI\n' >"$CODE/GEMINI.md"
}

# run [HOME_DIR]: set OUT (stdout and stderr) and RC.
run() {
  RC=0
  OUT="$(bash "$LINK" "$CODE" "${1-$HOME_SANDBOX}" 2>&1)" || RC=$?
}

# link_of PATH: the target of PATH when it is a symlink, else "file".
link_of() {
  if [[ -L "$1" ]]; then readlink "$1"; else echo file; fi
}

test_start "gemini_and_agy_global_rules_link_to_code_gemini"
fresh
run
assert_equals "0" "$RC" "exits 0"
assert_equals "$CODE/GEMINI.md" "$(link_of "$HOME_SANDBOX/.gemini/GEMINI.md")" "Gemini CLI global GEMINI.md links to ~/Code/GEMINI.md"
assert_equals "$CODE/GEMINI.md" "$(link_of "$HOME_SANDBOX/.gemini/config/GEMINI.md")" "Antigravity global GEMINI.md links to ~/Code/GEMINI.md"

test_start "code_standards_stay_plain_copies"
fresh
run
for f in AGENTS.md GEMINI.md; do
  assert_equals "file" "$(link_of "$CODE/$f")" "Code/$f is not turned into a link"
done

test_start "an_identical_copy_becomes_a_link"
fresh
cp "$CODE/GEMINI.md" "$HOME_SANDBOX/.gemini/GEMINI.md"
run
assert_equals "$CODE/GEMINI.md" "$(link_of "$HOME_SANDBOX/.gemini/GEMINI.md")" "an identical copy is replaced by the link"

test_start "a_link_elsewhere_is_repointed"
fresh
ln -s "$WORK/elsewhere" "$HOME_SANDBOX/.gemini/GEMINI.md"
run
assert_equals "$CODE/GEMINI.md" "$(link_of "$HOME_SANDBOX/.gemini/GEMINI.md")" "a link elsewhere is repointed"

test_start "a_second_run_says_nothing"
run
assert_equals "0|" "$RC|$OUT" "a link that is already right is left alone"
assert_equals "$CODE/GEMINI.md" "$(link_of "$HOME_SANDBOX/.gemini/GEMINI.md")" "and still there"

test_start "edited_agy_global_rule_is_kept"
fresh
printf 'custom rule\n' >"$HOME_SANDBOX/.gemini/config/GEMINI.md"
run
assert_equals "0" "$RC" "exits 0"
assert_equals "custom rule" "$(cat "$HOME_SANDBOX/.gemini/config/GEMINI.md")" "edited global rule is not clobbered"
assert_contains "kept ${HOME_SANDBOX}/.gemini/config/GEMINI.md" "$OUT" "names the kept global rule"

test_start "no_gemini_dirs_is_a_no_op"
fresh
rm -rf "$HOME_SANDBOX/.gemini"
run
assert_equals "0|" "$RC|$OUT" "exits 0 and says nothing"
assert_equals "" "$(ls -A "$HOME_SANDBOX")" "creates nothing"

test_start "no_home_or_no_code_gemini_is_a_no_op"
fresh
run ""
assert_equals "0|file" "$RC|$(link_of "$HOME_SANDBOX/.gemini/GEMINI.md" 2>/dev/null)" "without HOME_DIR nothing is linked"
rm "$CODE/GEMINI.md"
run
if [[ -e "$HOME_SANDBOX/.gemini/GEMINI.md" || -L "$HOME_SANDBOX/.gemini/GEMINI.md" ]]; then made=yes; else made=no; fi
assert_equals "0|no" "$RC|$made" "without ~/Code/GEMINI.md no dangling link is made"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
