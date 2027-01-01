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

test_start "words_after_two_dashes_are_kept_as_they_are"
kept="$(
  set -e
  _dot_take_common "config status" --quiet -- --quiet
  printf '%s' "${_KEPT[*]}"
)"
assert_equals "0|-- --quiet" "$?|$kept" "and that is no failure, which would end dot"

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
refused "ai open" --foo ai --foo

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

test_start "an_option_without_its_value_is_refused"
asked=0 wrong=""
while IFS='|' read -r _ spelling long short value _; do
  [[ -n "$value" ]] || continue
  ! _dot_record pass "$spelling" || [[ "$_REC" != options* ]] || continue
  for word in --"$long" ${short:+-"$short"}; do
    asked=$((asked + 1))
    # shellcheck disable=SC2086
    route $spelling "$word"
    [[ "$RC|$OUT|$ERR" == "64||dot: '$word' needs a value: $value; run 'dot help $spelling' [dot.cli.E0005]" ]] ||
      wrong+="$spelling $word: $RC $OUT $ERR"$'\n'
  done
done < <(grep '^flag|' <<<"$_DOT_TABLE")
assert_equals "" "$wrong" "of every command, before anything runs: dot ui select --prompt never ended"
assert_true "[[ $asked -gt 50 ]]" "$asked options were asked"
taken fleet apply --cmd=
taken session new work --cwd

test_start "a_value_may_look_like_an_option"
refused "shell alias export" -x shell alias export --output -x -x

test_start "help_and_verbose_are_everywhere"
taken shell clean --verbose
taken shell clean -v

# common OPTION WANT WORD...: the words run as WANT, and OPTION is gone.
common() {
  local option="$1" want="$2"
  shift 2
  route "$@"
  assert_equals "0||$want" "$RC|$ERR|$OUT" "dot $* ($option is not passed on)"
}

test_start "every_command_takes_the_four_common_options"
asked=0 wrong=""
while IFS='|' read -r _ spelling run _; do
  [[ -n "$run" ]] || continue
  # shellcheck disable=SC2086 # a spelling is words
  route $spelling
  want="$OUT"
  for option in --quiet -q --plain --no-color --no-motion; do
    asked=$((asked + 1))
    ! _dot_flag_known "$spelling" "$option" || continue # its own
    # shellcheck disable=SC2086
    route $spelling "$option"
    [[ "$RC|$OUT" == "0|$want" ]] || wrong+="$spelling $option: $RC $OUT $ERR"$'\n'
  done
done < <(grep '^cmd|' <<<"$_DOT_TABLE")
assert_equals "" "$wrong" "and runs as it does without them"
assert_true "[[ $asked -gt 500 ]]" "$asked lines were asked"

test_start "a_common_option_is_taken_wherever_an_option_may_stand"
common --plain "@tool list" tool list --plain
common --quiet "@shell alias export --output x -- --quiet" shell alias export --quiet --output x -- --quiet
common --no-color "@doctor" doctor --no-color
common --no-color "version" version --no-color
taken_help="$(_dot_names help tool)"
assert_equals "$taken_help" "$(_dot_names help tool --plain)" "dot help tool --plain"
refused "tool list" --quite tool list --plain --quite

test_start "a_word_for_another_program_is_left_alone"
taken agent run claude --plain
taken ai run claude --quiet
taken fleet apply --cmd --quiet --host a
taken security score show --quiet
common --no-motion "@agent run claude --quiet" agent run --no-motion claude --quiet

test_start "each_common_option_sets_what_the_programs_read"
# means OPTION: the variables a command with OPTION sees.
means() {
  (
    unset NO_COLOR DOTFILES_NO_TUI DOTFILES_NO_MOTION DOT_QUIET DOTFILES_SHOW_LOGO
    _dot_names tool list "$1"
    printf '%s\n' "${NO_COLOR:-}|${DOTFILES_NO_TUI:-}|${DOTFILES_NO_MOTION:-}|${DOT_QUIET:-}|${DOTFILES_SHOW_LOGO:-}"
  )
}
assert_equals "1||||" "$(means --no-color)" "--no-color"
assert_equals "1|1|||" "$(means --plain)" "--plain"
assert_equals "||1||" "$(means --no-motion)" "--no-motion"
assert_equals "|||1|0" "$(means --quiet)" "--quiet"
_dot_names security score show --quiet
assert_equals "1|@security score show --quiet" "${DOT_QUIET:-}|${_ARGV[*]}" "a command with its own --quiet gets both"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
