#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot cli remove <part>` and `dot cli install <part>` switch a part of dot off
# and on, and the rest goes on without it.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/trace_env.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1 DOTFILES_NONINTERACTIVE=1
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME XDG_DATA_HOME
mkdir -p "$HOME"
OFF="$HOME/.config/dot/parts-off"

# run ARGS...: dot, its words in OUT and its status in RC.
run() {
  RC=0
  OUT="$(bash "$REPO_ROOT/bin/dot" "$@" </dev/null 2>&1)" || RC=$?
}
off() { tr '\n' ' ' <"$OFF"; }

test_start "removing_a_part_is_a_preview_first"
run cli remove ai
assert_equals "0" "$RC" "it ends well"
assert_contains "rerun with --yes" "$OUT" "and says how to do it"
assert_file_not_exists "$OFF" "nothing is written"

test_start "a_part_that_is_off_is_gone_and_says_how_to_come_back"
run cli remove ai --yes
assert_equals "0 ai " "$RC $(off)" "it is on the list"
run ai list
assert_equals "127 dot: 'dot ai' is switched off; 'dot cli install ai --yes' brings it back [dot.cli.E0001]" "$RC $OUT" "its commands"
run help
assert_not_contains "install, route and run coding agents" "$OUT" "the overview"
run help ai
assert_contains "dot ai is switched off" "$OUT" "its help"
run cli list
assert_contains "dot cli install ai --yes" "$OUT" "the list names it"
run agent mode list
assert_equals "0" "$RC" "another part goes on"

test_start "a_program_of_the_same_name_does_not_take_its_place"
mkdir -p "${WORK:?}/bin"
printf '#!/bin/sh\necho taken\n' >"${WORK:?}/bin/dot-ai"
chmod +x "${WORK:?}/bin/dot-ai"
PATH="$WORK/bin:$PATH" DOT_ALLOW_PATH_PLUGINS=1 run ai
assert_not_contains "taken" "$OUT" "also where such programs are allowed"

test_start "a_path_is_no_part"
run cli remove cli/../fleet --yes
assert_equals "ai " "$(off)" "also when it leads to one"
run cli remove fleet/../fleet --yes
assert_equals "ai " "$(off)" "or begins with one"
run cli remove fleet ai
assert_equals "64" "$RC" "one at a time: $OUT"

test_start "two_parts_off_and_one_on_again"
run cli remove fleet --dry-run
assert_equals "0 ai " "$RC $(off)" "a preview may be asked for, and writes nothing"
run cli remove fleet --yes
run cli remove fleet --yes
assert_contains "is off already" "$OUT" "once is enough"
assert_equals "ai fleet " "$(off)" "both are on the list, once"
run cli install ai
assert_contains "Preview only" "$OUT" "a preview first"
assert_equals "ai fleet " "$(off)" "that writes nothing"
run cli install --yes ai
assert_equals "0 fleet " "$RC $(off)" "the other stays off"
run ai --version
assert_contains "dot-ai " "$OUT" "it is back"
run cli install fleet --yes
assert_file_not_exists "$OFF" "with none off there is no file"
run cli install fleet --yes
assert_contains "comes with dot, and is on" "$OUT" "nothing to do"

test_start "a_list_that_cannot_be_written_is_said"
mkdir -p "$HOME/.config"
rm -rf "${HOME:?}/.config/dot"
printf 'a file\n' >"$HOME/.config/dot"
run cli remove fleet --yes
assert_equals "1" "$RC" "it ends with an error"
assert_contains "nothing changed" "$OUT" "and says what that means"
rm "${HOME:?}/.config/dot"
OUT="$(bash "$REPO_ROOT/plugins/cli/libexec/parts.sh" burn 2>&1)" && RC=0 || RC=$?
assert_equals "127|dot: 'dot cli burn' is not a command; run 'dot help cli'" "$RC|$OUT" "nor another word"

test_start "what_dot_needs_cannot_be_switched_off"
for part in cli config ui; do
  run cli remove "$part" --yes
  assert_equals "1" "$RC" "dot cli remove $part"
done
mkdir -p "${OFF%/*}"
printf 'cli\nconfig\n../x\n\nui' >"$OFF"
run cli list
assert_equals "0" "$RC" "not by hand either"
rm -f "$OFF"

test_start "dot_goes_on_without_any_one_of_its_parts"
for manifest in "$REPO_ROOT"/plugins/*/dot-plugin.toml; do
  part="${manifest%/*}"
  part="${part##*/}"
  case "$part" in cli | config | ui) continue ;; esac
  mkdir -p "${OFF%/*}"
  printf '%s\n' "$part" >"$OFF"
  run "$part"
  assert_contains "'dot $part' is switched off" "$OUT" "dot $part"
  run help
  assert_equals "0" "$RC" "dot help without $part"
  run cli list
  assert_equals "0" "$RC" "dot cli list without $part"
done
rm -f "$OFF"

test_start "a_part_that_is_not_there_is_named_as_one"
bare="$(mktemp -d "${TMPDIR:-/tmp}/dot-bare.XXXXXX")"
mkdir "$bare/plugins"
trace_copy "$REPO_ROOT/bin" "$bare/bin"
trace_copy "$REPO_ROOT/lib" "$bare/lib"
for part in "$REPO_ROOT"/plugins/*/; do
  [[ "$part" == */fleet/ ]] || ln -s "${part%/}" "$bare/plugins/"
done
for words in "fleet" "fleet status --json" "fleet --help"; do
  RC=0
  # shellcheck disable=SC2086
  OUT="$(bash "$bare/bin/dot" $words 2>&1 </dev/null)" || RC=$?
  assert_equals "127" "$RC" "dot $words"
  assert_contains "'dot fleet' is a part of dot that is not installed here" "$OUT" "says what it is"
done
OUT="$(bash "$bare/bin/dot" flet 2>&1 </dev/null)" || true
assert_contains "is not a command" "$OUT" "a word that is no part is none"
rm -rf "${bare:?}"

test_start "faults_change_nothing"
run cli remove ai fleet --yes
assert_equals "64" "$RC" "two names"
if [[ "$(id -u)" != 0 ]]; then
  chmod a-w "${OFF%/*}"
  run cli remove ai --yes
  chmod u+w "${OFF%/*}"
  assert_equals "1" "$RC" "a folder that cannot be written"
  assert_contains "nothing changed" "$OUT" "it says so"
fi
test_start "an_installed_module_of_that_name_comes_first"
if command -v jq >/dev/null 2>&1; then
  module="$HOME/.local/share/dotfiles/modules/tool"
  mkdir -p "$module"
  printf '{"name":"tool","version":"1.0.0","description":"x"}\n' >"$module/installed.json"
  run cli remove tool --yes
  assert_not_contains "is off" "$OUT" "it is not taken for the part"
  assert_file_not_exists "$OFF" "which stays on"
  rm -rf "${module:?}"
else
  test_skip "jq is not installed"
fi

test_start "any_other_name_is_a_module"
run cli remove no-such-module --yes
assert_contains "not installed by dot" "$OUT" "any other name is a module"

print_summary
