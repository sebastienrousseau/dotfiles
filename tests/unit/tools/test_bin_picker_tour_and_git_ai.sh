#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Three tools that drive other programs, run against stubs of those programs:
# what tmux-sessionizer offers, how git-ai-commit and git-ai-diff call each
# provider, and which pages the tour shows.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BIN_DIR="$REPO_ROOT/defaults/dot_local/bin"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
export WORK
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/stubs" "$WORK/home"

# stub <tool> <body>
stub() {
  printf '#!/bin/bash\n%s\n' "$2" >"${WORK:?}/stubs/$1"
  chmod +x "${WORK:?}/stubs/$1"
}

# run_tool <script> <args...>: with the stubs first and a HOME of its own.
run_tool() {
  local script="$1"
  shift
  HOME="$WORK/home" PATH="$WORK/stubs:$PATH" bash "$BIN_DIR/$script" "$@" 2>&1 </dev/null
}

# --- tmux-sessionizer: sessions, then zoxide, then the other projects ---
test_sessionizer_lists_open_sessions_first() {
  mkdir -p "$WORK/src"/{open,my.app,plain}
  stub tmux 'case "$*" in
    "list-sessions -F"*) echo "open|2w|attached" ;;
    "has-session -t =open:") ;;
    *) exit 1 ;;
  esac'
  stub zoxide 'printf "%s\n" "$WORK/src/my.app" "$WORK/src/open" /gone'
  stub fzf 'cat >"$WORK/list"; exit 130'
  test_start "sessionizer_list"
  TMUX_SESSIONIZER_DIRS="$WORK/src" run_tool executable_tmux-sessionizer >/dev/null
  assert_equals "0" "$?" "leaving the picker is not an error"
  assert_equals $'●\topen\t2w attached\n◆\tmy_app\t'"$WORK"$'/src/my.app\n○\tplain\t'"$WORK/src/plain" \
    "$(sed $'s/\033\\[[0-9;]*m//g' "$WORK/list" | tr -s ' ' | sed $'s/\t /\t/')" \
    "each project once, under the first group that has it"
}

# --- git-ai-*: the prompt goes to each provider the way it reads it ---
test_git_ai_providers() {
  local provider expected
  git init -q "$WORK/repo"
  echo one >"$WORK/repo/file"
  git -C "$WORK/repo" add file
  cd "$WORK/repo" || return
  for provider in claude aider agy sgpt ollama; do
    # shellcheck disable=SC2016
    stub "$provider" 'args=("${@%%[ $'"'\\n'"']*}"); echo "'"$provider"' ${args[*]}" >>"$WORK/calls"
      echo "\`\`\`text"; echo "feat: add file"; echo "\`\`\`"; exit "$(cat "$WORK/status")"'
  done
  for provider in "claude --print" "aider --message Generate --no-git --yes" "agy " "sgpt Generate" \
    "ollama run llama3.2"; do
    test_start "git_ai_commit_${provider%% *}"
    : >"$WORK/calls"
    echo 0 >"$WORK/status"
    expected="$(run_tool executable_git-ai-commit --provider "${provider%% *}")"
    assert_equals "$provider" "$(cat "$WORK/calls")" "the command line of the provider"
    assert_contains "---
feat: add file
---" "$expected" "its answer without the fences"

    test_start "git_ai_commit_makes_no_message_of_what_a_failed_${provider%% *}_said"
    echo 3 >"$WORK/status"
    expected="$(run_tool executable_git-ai-commit --provider "${provider%% *}")"
    assert_not_contains "feat: add file" "$expected" "the words of an agent that failed are not shown"
    assert_contains "Failed to generate commit message" "$expected" "and it says so"

    test_start "git_ai_diff_${provider%% *}"
    : >"$WORK/calls"
    expected="$(run_tool executable_git-ai-diff --staged --provider "${provider%% *}")"
    assert_equals "${provider/Generate/You}" "$(cat "$WORK/calls")" "the command line of the provider"
    assert_contains "feat: add file" "$expected" "its review is shown"
  done
  test_start "git_ai_unknown_provider"
  assert_contains "Unknown provider: nope" "$(run_tool executable_git-ai-commit -p nope)" "it is refused"
}

# --- tour: gum draws the pages; each question can end it ---
test_tour_shows_its_pages() {
  local pages
  # shellcheck disable=SC2016
  stub gum 'case "$1" in
    style) shift; while [[ "$1" == --* ]]; do [[ "$1" == --bold ]] || shift; shift; done; echo "page: ${1##*$'"'\\n'"'}" >>"$WORK/pages" ;;
    confirm) [[ "$2" != "${STOP_AT:-}" ]] ;;
    choose) echo "Run dot doctor" ;;
  esac'
  stub dot '[[ "$1" == version ]] && echo "x .dotfiles 1.2.3" || echo "ran: dot $*" >>"$WORK/pages"'
  stub clear ':'
  # tour <stop at>: run it on a terminal.
  tour() {
    : >"$WORK/pages"
    STOP_AT="$1" PATH="$WORK/stubs:$PATH" python3 -c \
      'import os, pty, sys; sys.exit(os.waitstatus_to_exitcode(pty.spawn(sys.argv[1:])))' \
      sh "$BIN_DIR/executable_tour" >/dev/null 2>&1 </dev/null
  }

  test_start "tour_all_pages"
  tour ""
  assert_equals "0" "$?" "the tour ends well"
  pages="$(cat "$WORK/pages")"
  assert_equals "page: v1.2.3 · Infrastructure‑grade shell environment
page: Shell & configuration
page: Check health
page: Secrets (age)
page: Security (opt‑in)
page: Themes & UX
page: Projects & sandbox
page: Linting & Performance
page: You’re all set!
ran: dot doctor" "$pages" "every page in order, then the choice"

  test_start "tour_stops_when_asked"
  tour "Next: Secrets"
  assert_equals "0" "$?" "no is not an error"
  assert_equals "page: Check health" "$(tail -n 1 "$WORK/pages")" "no page after the refusal"
}

test_sessionizer_lists_open_sessions_first
test_git_ai_providers
test_tour_shows_its_pages

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
