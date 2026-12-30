#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# `dot ai ask` asks what you typed: every word, whether you quoted them or
# not. Only the first word reached the agent, and a question that began with
# a dash was an option to the search of the dotfiles.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

sandbox_stub dot <<'EOF'
printf '%s\n' "$@" >"$WORK/asked"
EOF
sandbox_stub rg <<'EOF'
printf '%s|' "$@" >"$WORK/searched"
echo "a line of the dotfiles"
EOF

# ask WORD...: the question that the agent got.
ask() {
  : >"$WORK/asked"
  env -i HOME="$SANDBOX_HOME" WORK="$WORK" PATH="$STUBS:$WORK/base" DOTFILES_DIR="$REPO_ROOT" NO_COLOR=1 \
    "$BASH" "$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai" "$@" >"$WORK/out" 2>&1
  sed -n 's/^User Question: //p' "$WORK/asked"
}

test_start "the_whole_question_is_asked"
assert_equals "which key lists files" "$(ask which key lists files)" "words that are not quoted"
assert_equals "which key lists files" "$(ask "which key lists files")" "the same, quoted"
assert_contains "a line of the dotfiles" "$(cat "$WORK/asked")" "with what the dotfiles say"

test_start "a_question_is_never_an_option"
assert_equals "--files is what" "$(ask --files is what)" "it is asked as typed"
assert_contains "|-e|--files|what|" "$(cat "$WORK/searched")" "and searched for as text"

# "how do I" is in every file: with it, the text was longer than one argument
# may be, and the question reached nobody.
test_start "short_words_are_not_searched_for"
ask how "do" I list the files >/dev/null
assert_contains "|-e|list|files|" "$(cat "$WORK/searched")" "only words that say something"
ask is it on >/dev/null
assert_contains "|-e|is|it|on|" "$(cat "$WORK/searched")" "unless there are no others"

test_start "a_common_word_does_not_make_the_question_too_long"
sandbox_stub rg <<'EOF'
yes "a line of the dotfiles" | head -n 20000
EOF
assert_equals "which files are there" "$(ask which files are there)" "it still reaches the agent"
assert_equals "true" "$([[ $(wc -c <"$WORK/asked") -lt 50000 ]] && echo true || echo false)" "with a part of what was found"

test_start "no_question_asks_nobody"
assert_equals "" "$(ask)" "nothing is sent"
assert_contains "Usage: dot ai ask" "$(cat "$WORK/out")" "the usage is shown"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
