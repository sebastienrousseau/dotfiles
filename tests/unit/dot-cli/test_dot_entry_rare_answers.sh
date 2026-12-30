#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# What bin/dot does before any command runs: the help on a word that is no
# command, and a locale this machine does not have.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── dot help WORD ────────────────────────────────────────────────────────────
test_start "help_on_help_has_the_summary_that_comes_with_examples"
with_lib tests/framework/assertions.sh '"$BASH" "$ROOT/bin/dot" help help'
assert_equals "0" "$RC" "it succeeds"
assert_contains "Show the overview or a focused command reference." "$OUT" "it wins over the short one of the overview"
assert_equals "Examples
dot help
dot help doctor
dot help all" "$(sed -n '/Examples/,$p' <<<"$OUT" | grep -oE 'Examples|dot .*[a-z]')" "and each example is shown"

test_start "help_without_examples_has_no_heading_for_them"
with_functions bin/dot "_dot_help_word" '_dot_help_about() { _ABOUT="what it does" _EXAMPLES=""; }
  ui_dot_banner() { :; }; ui_header() { :; }; ui_section() { echo "heading $1"; }; ui_info() { echo "$2"; }; _dot_help_word word'
assert_equals "0|
what it does" "$RC|$OUT" "the summary is the end of it"

# ── a locale from another machine ────────────────────────────────────────────
test_start "an_unknown_locale_becomes_one_that_is_here"
here=C
[[ "$(LC_ALL=C.UTF-8 "$BASH" -c 'x=é; echo ${#x}' 2>/dev/null)" != 1 ]] || here=C.UTF-8
[[ "$OSTYPE" != darwin* ]] || here=en_US.UTF-8
with_functions bin/dot _dot_locale 'export LC_ALL=xx_XX.UTF-8; "$BASH" -c "source \"\$1\"; _dot_locale; echo \"\$LC_ALL\"" _ "$1" 2>/dev/null'
assert_equals "$here" "$(tail -n 1 <<<"$OUT")" "one in which an accented letter is still one letter, if there is one"
locale_on_a_mac() {
  with_functions bin/dot _dot_locale "export LC_ALL=$1"'; "$BASH" -c "OSTYPE=darwin25; source \"\$1\"; _dot_locale; echo \"\$LC_ALL\"" _ "$1" 2>/dev/null'
  tail -n 1 <<<"$OUT"
}
assert_equals "en_US.UTF-8" "$(locale_on_a_mac xx_XX.UTF-8)" "on a Mac, whose bash counts letters without the locale too"
assert_equals "xx_XX" "$(locale_on_a_mac xx_XX)" "one that is not UTF-8 is left alone"

print_summary
