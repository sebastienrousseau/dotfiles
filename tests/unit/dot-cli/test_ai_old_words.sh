#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016 # the fakes are written with literal $*
# The old words of a domain (ai chat, ai watch, agent a2a-card, ...): each
# runs as before and names its new command once per terminal; from 0.2.582
# on it runs nothing, not even as a prompt for a model. And `dot ai status
# --watch`, which replaces `dot ai watch`.
# The dispatcher is pinned to a version, so this holds in any release.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/pinned_dot.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-ai-old.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home"
for tool in dot-ai-tui dot-ai-proxy claude; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\n' "$tool" "$WORK" >"$WORK/bin/$tool"
  chmod +x "${WORK:?}/bin/$tool"
done
NOW="$(pinned_dot "$WORK/now" 0.2.581)"
LATER="$(pinned_dot "$WORK/later" 0.2.582)"

# run DOT WORD...: RC, $WORK/err, and what was started in $CALLS.
run() {
  local dot="$1"
  shift
  : >"$WORK/calls"
  RC=0
  env -u XDG_STATE_HOME -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_RUNTIME_DIR \
    HOME="$WORK/home" PATH="$WORK/bin:$PATH" NO_COLOR=1 TERM=dumb DOTFILES_NO_TUI=1 \
    "$BASH" "$dot" "$@" >"$WORK/out" 2>"$WORK/err" </dev/null || RC=$?
  CALLS="$(cat "$WORK/calls")"
  ERR="$(cat "$WORK/err")"
}
new_terminal() { rm -rf "${WORK:?}/home/.local/state/dot"; }

# WORDS|NEW COMMAND|WHAT STARTS
while IFS='|' read -r words new started; do
  read -r domain word _ <<<"$words"
  name="$domain $word"
  new_terminal
  test_start "old_word_${words// /_}"
  # shellcheck disable=SC2086 # the words of one command
  run "$NOW" $words
  assert_equals "dot: 'dot $name' is deprecated; use 'dot $new' (it stops working in 0.2.582)" \
    "$(grep deprecated <<<"$ERR")" "names the new command once"
  [[ -z "$started" ]] || assert_equals "$started" "$CALLS" "and runs as before"
  # shellcheck disable=SC2086
  run "$NOW" $words
  assert_not_contains "deprecated" "$ERR" "the next one in this terminal is quiet"

  test_start "ended_word_${words// /_}"
  # shellcheck disable=SC2086
  run "$LATER" $words
  assert_equals "127" "$RC" "from its release on it is gone"
  assert_contains "'dot $name' was removed; use 'dot $new'" "$ERR" "with the new command"
  assert_equals "" "$CALLS" "and nothing starts"
done <<'EOT'
ai watch|ai status --watch|dot-ai-tui watch
ai dashboard|ai|
ai dash|ai|
ai proxy status|ai gateway serve|dot-ai-proxy status
ai local off|ai gateway serve|dot-ai-proxy local off
ai chat claude|ai start|
ai serve status|ai gateway serve|
agent a2a-card --json|agent card show --a2a|
EOT

test_start "every_word_that_ends_is_tested_here"
listed="$(sed -n "/^done <<'EOT'/,/^EOT/p" "${BASH_SOURCE[0]}" | awk -F'[ |]' 'NF > 2 && $1 != "done" { print $1 " " $2 }' | sort)"
assert_equals "$(awk -F'|' '$1 == "alias" && $2 ~ / / && ($3 == "deprecated" || $5 == "0.2.582") { print $2 }' "$REPO_ROOT/lib/dot/data/commands.txt" | sort)" \
  "$listed" "a new one needs a line above"

test_start "the_published_card_has_a_spelling_that_stays"
run "$REPO_ROOT/bin/dot" agent card show --a2a --json
assert_equals "true true" "$(jq -r '"\(has("specVersion")) \(has("skills"))"' "$WORK/out")" "it is the A2A card"
assert_equals "" "$ERR" "and warns of nothing"
run "$REPO_ROOT/bin/dot" agent card show --json
assert_equals "true false" "$(jq -r '"\(has("profiles")) \(has("skills"))"' "$WORK/out")" "without --a2a it is dot's own"

test_start "help_is_no_old_word"
run "$LATER" ai --help
assert_equals "0" "$RC" "dot ai --help still shows help"

test_start "status_watch_follows_the_agents"
run "$NOW" ai status --watch
assert_equals "0" "$RC" "exits as the watcher does"
assert_equals "dot-ai-tui watch" "$CALLS" "starts the watcher"
assert_equals "" "$ERR" "and warns of nothing"

test_start "status_watch_takes_no_other_option"
for other in "--watch --json" "--json --watch" "--fleet --watch"; do
  # shellcheck disable=SC2086
  run "$NOW" ai status $other
  assert_equals "64" "$RC" "$other is wrong usage"
  assert_contains "usage: dot ai status --watch [service on|off|status]" "$ERR" "and gives the usage"
  assert_equals "" "$CALLS" "nothing starts"
done

test_start "status_refuses_an_unknown_option"
run "$NOW" ai status --wach
assert_equals "64" "$RC" "a mistyped option is not a prompt"
assert_equals "" "$CALLS" "nothing starts"

test_start "check_names_a_command_that_help_lists"
# `dot ai check` pointed at `dot ai eco`, which no help shows.
run "$NOW" ai check
named="$(sed -n "s/.*suite tools.*'dot ai \([a-z]*\).*/\1/p" "$WORK/out")"
run "$NOW" ai --help
assert_contains "dot ai ${named:-nothing} " "$(cat "$WORK/out")" "'dot ai $named' is in dot ai --help"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
