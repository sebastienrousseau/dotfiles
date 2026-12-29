#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The one check of a command's options (ADR-020 N18, lib/dot/options.sh). Only
# the router is called: it says what would run, and nothing runs. Every
# command is asked, from the table itself, so a new one is covered too.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-options.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache"
mkdir -p "$HOME"
VERSION=0.0.0
_DOT_SRC="$REPO_ROOT"
source "$REPO_ROOT/lib/dot/names.sh"
source "$REPO_ROOT/lib/dot/options.sh"
_dot_table_load

# route WORD...: RC and OUT of the router: 0 and the words it would run.
route() {
  RC=0
  OUT="$(_dot_names "$@" 2>"$WORK/err" && printf '%s' "${_ARGV[*]}")" || RC=$?
  ERR="$(<"$WORK/err")"
}

# refused SPELLING OPTION WORD...: the words exit 64 and name both.
refused() {
  local spelling="$1" option="$2"
  shift 2
  route "$@"
  assert_equals "64|dot: unknown option '$option' for 'dot $spelling'; run 'dot help $spelling' [dot.cli.E0004]" \
    "$RC|$ERR" "dot $*"
}

# taken WORD...: the words are routed, with every option still among them.
taken() {
  route "$@"
  assert_equals "0|" "$RC|$ERR" "dot $*"
}

test_start "no_command_takes_an_option_it_does_not_declare"
asked=0 wrong=""
while IFS='|' read -r _ spelling run _; do
  [[ -n "$run" ]] || continue # declared, not built
  ! _dot_record pass "$spelling" || [[ "$_REC" != options* ]] || continue
  asked=$((asked + 1))
  # shellcheck disable=SC2086 # a spelling is words
  route $spelling --no-such-option
  [[ "$RC|$OUT" == "64|" && "$ERR" == *"'dot $spelling'"* ]] || wrong+="$spelling: $RC $ERR"$'\n'
done < <(grep '^cmd|' <<<"$_DOT_TABLE")
assert_equals "" "$wrong" "each says so with 64, and nothing is run"
assert_true "[[ $asked -gt 100 ]]" "$asked commands were asked"

test_start "every_declared_option_is_taken"
asked=0 wrong=""
while IFS='|' read -r _ spelling long short value _; do
  words=(--"$long")
  [[ -z "$short" ]] || words+=("-$short")
  for word in "${words[@]}"; do
    asked=$((asked + 1))
    # An option that takes a value is given one that looks like an option.
    # shellcheck disable=SC2086
    route $spelling "$word" ${value:+-1}
    [[ "$RC" == 0 && " $OUT " == *" $word"* || "$RC$ERR" == 0 ]] || wrong+="$spelling $word: $RC $ERR"$'\n'
  done
done < <(grep '^flag|' <<<"$_DOT_TABLE")
assert_equals "" "$wrong" "long and short, with its value"
assert_true "[[ $asked -gt 150 ]]" "$asked options were asked"

test_start "a_mistyped_option_is_refused"
refused "config update" --dry-rnu config update --dry-rnu
refused "fleet apply" --hots fleet apply --cmd uptime --hots b
refused "secret cert new" --principle secret cert new --ttl 1h --principle me
refused "system update" --nope update --nope
refused "doctor drift show" --jso doctor drift --jso
refused "cli list" --foo cli list --available --foo
refused "config update" --d.y-run config update --d.y-run

test_start "the_domain_word_alone_takes_its_default_commands_options"
taken doctor --heal --dry-run
taken fleet --json
taken mcp -s
refused "doctor check" --foo doctor --foo
refused "fleet status" --foo fleet --foo
refused "secret status" --foo secret --foo
refused "top" --foo top --foo
refused "ai" --foo ai --foo

test_start "words_for_another_program_are_not_read"
taken agent run claude --any -x
taken ai run --no-network claude --any
taken session new a --any
taken secret set KEY -value
taken config diff --any
RC=0
(_dot_check_options "cli hook run" --any) || RC=$?
assert_equals "0" "$RC" "and that is no failure"
RC=0
(_dot_check_options "shell alias export" -- -x) || RC=$?
assert_equals "0" "$RC" "nor is what follows two dashes"
refused "agent run" --any agent run --any claude

test_start "values_and_what_follows_two_dashes_are_not_options"
taken fleet apply --cmd "--version" --host a
taken fleet apply --cmd=--version
taken shell alias export -- -x
taken shell alias export --output
refused "shell alias export" -x shell alias export --output -x -x

test_start "help_and_verbose_are_everywhere"
taken shell clean --verbose
taken shell clean -v

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
