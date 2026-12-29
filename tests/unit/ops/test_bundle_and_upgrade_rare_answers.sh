#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The tools that dot system update moves, and the checkout a bundle holds. mise
# is a stand-in that writes down what it is asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# upgrade FAILS: the phase of the tools, where `mise FAILS` ends with 1.
upgrade() {
  with_lib plugins/system/libexec/system/upgrade.sh 'mkdir -p .local/bin; printf "#!/bin/sh\necho \"\$1\"\n[ \"\$1\" != \"$FAILS\" ]\n" >.local/bin/mise
    chmod +x .local/bin/mise; PATH="$HOME/.local/bin:$PATH"; dot_mise_missing() { :; }; rc=0; _dot_upgrade_mise || rc=$?; echo "$rc"'
}
test_start "the_tools_are_upgraded_and_one_failure_does_not_stop_the_rest"
steps="self-update
install
upgrade"
FAILS=nothing upgrade
assert_equals "0|$steps
0" "$RC|$OUT" "all three steps, and success"
for step in $steps; do
  FAILS="$step" upgrade
  assert_equals "0|$steps
1" "$RC|$OUT" "a $step that fails fails the phase"
done

test_start "without_a_home_no_tool_is_touched"
for phase in _dot_upgrade_mise _dot_upgrade_prune; do
  with_lib plugins/system/libexec/system/upgrade.sh 'mise() { echo "mise $1"; }; _dot_upgrade_keeps() { return 1; }; rc=0
    HOME="$HOME/gone" '"$phase"' 2>/dev/null || rc=$?; echo "$rc"'
  assert_equals "0|1" "$RC|$OUT" "$phase"
done

test_start "tools_that_nothing_asks_for_are_named"
list='has_command() { return 1; }; ui_warn() { echo "$1"; }; ui_info() { :; }; '
with_functions plugins/tool/libexec/tool.sh _tool_list "$list"'mise() { [[ "$1" != prune ]] || return 1; }; _tool_list'
assert_equals "0|
orphan installs" "$RC|$OUT" "when mise has some to remove"
with_functions plugins/tool/libexec/tool.sh _tool_list "$list"'mise() { :; }; _tool_list'
assert_equals "0|" "$RC|$OUT" "and only then"

test_start "a_bundle_holds_the_checkout_that_is_applied"
bundle='SCRIPT_DIR="$HOME"; mkdir co other; dot_applied_tree() { echo "$HOME/co"; }; '
with_functions scripts/ops/bundle.sh _bundle_tree "$bundle"'DOTFILES_DIR="$HOME/other" _bundle_tree; ln -s co .dotfiles; _bundle_tree
  dot_applied_tree() { return 1; }; DOTFILES_DIR="$HOME/other" _bundle_tree'
assert_equals "0|$H/co
$H/.dotfiles
$H/other" "$RC|$OUT" "by the name a person gave it, or the one that is set when chezmoi names none"

print_summary
