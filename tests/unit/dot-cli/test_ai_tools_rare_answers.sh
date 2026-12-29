#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Installing and updating agents when a step on the way fails: what is said,
# and what is put back. Every program here is a stand-in.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── an agent with an installer of its own ────────────────────────────────────
test_start "an_agent_that_updates_itself_says_when_it_could_not"
perplexity='_AI_NATIVE_FAILED=0; ui_warn() { echo "$1: $2"; }; '
with_lib plugins/ai/libexec/ai/ai-install.sh "$perplexity"'perplexity() { return 1; }; install_perplexity_native; echo "$_AI_NATIVE_FAILED"'
assert_equals "0|Perplexity CLI: update failed (continuing)
1" "$RC|$OUT" "and the update counts as failed"
with_lib plugins/ai/libexec/ai/ai-install.sh "$perplexity"'perplexity() { echo "asked to $1"; }; install_perplexity_native; echo "$_AI_NATIVE_FAILED"'
assert_equals "0|asked to update
0" "$RC|$OUT" "and is quiet when it did"

test_start "an_installer_runs_without_a_spinner_where_nothing_may_move"
with_lib plugins/ai/libexec/ai/ai-install.sh 'ui_motion_ok() { return 1; }; gum() { echo "gum $*"; }; ui_info() { echo "$1 $2"; }
  echo "echo installed" >installer; _ai_run_vendor_installer Tool "$HOME/installer" sh; ls -A'
assert_equals "0|Installing Tool via native installer
installed" "$RC|$OUT" "though gum is there; the installer goes afterwards"

test_start "an_installer_leaves_the_shell_files_as_they_were"
quiet='ui_motion_ok() { return 1; }; ui_info() { :; }; ui_warn() { echo "$1: $2"; }; mkdir -p .config/fish
  echo "mine" >.bashrc; echo "set mine" >.config/fish/config.fish; echo "first" >.zshrc; '
with_lib plugins/ai/libexec/ai/ai-install.sh "$quiet"'cat >installer <<"EOF"
echo "export PATH=x" | tee -a .bashrc .config/fish/config.fish >.profile
echo "an edit" >.zshrc
EOF
  _ai_run_vendor_installer Tool "$HOME/installer" sh
  for f in .bashrc .config/fish/config.fish .zshrc .profile; do echo "$f: $(paste -sd+ "$f")"; done'
assert_equals "0|.bashrc: mine
.config/fish/config.fish: set mine
.zshrc: an edit
.profile: export PATH=x" "$RC|$OUT" "without the line it added; an edit and a new file stay"

test_start "an_installer_does_not_run_when_the_shell_files_cannot_be_copied"
with_lib plugins/ai/libexec/ai/ai-install.sh "$quiet"'echo "echo installed" >installer; cp() { return 1; }
  _ai_run_vendor_installer Tool "$HOME/installer" sh; ls'
assert_equals "0|Tool: no copy of the shell files could be made, so nothing was installed (continuing)" "$RC|$OUT" "it says so, and leaves nothing behind"

# ── moving a pin ─────────────────────────────────────────────────────────────
pins='mkdir -p "$HOME/co/${_AI_CONF_D_SOURCE%/*}"; pins="$HOME/co/$_AI_CONF_D_SOURCE"; echo "bat = 1" >"$pins"
  _ai_pin_checkout() { echo "$HOME/co"; }; ui_info() { echo "$*"; }; ui_err() { echo "$2"; }; _ai_conf_d_deploy() { :; }; '
test_start "a_pin_without_room_for_a_copy_is_not_moved"
with_lib plugins/ai/libexec/ai/ai-update.sh "$pins"'_ai_pin_write() { echo written; }; mktemp() { return 1; }
  rc=0; _ai_pin_move bat 1 2 || rc=$?; echo "$rc"; cat "$pins"'
assert_equals "0|1
bat = 1" "$RC|$OUT" "it fails before it writes"

test_start "a_pin_that_cannot_be_written_is_put_back"
with_lib plugins/ai/libexec/ai/ai-update.sh "$pins"'_ai_pin_write() { echo half >"$pins"; return 1; }
  rc=0; _ai_pin_move bat 1 2 || rc=$?; echo "$rc"; cat "$pins"'
assert_equals "0|1
bat = 1" "$RC|$OUT" "and only the failure is told"
with_lib plugins/ai/libexec/ai/ai-update.sh "$pins"'_ai_pin_write() { rm "$pins"; mkdir "$pins"; return 1; }
  rc=0; _ai_pin_move bat 1 2 2>/dev/null || rc=$?; echo "$rc"'
assert_equals "0|could not put $H/co/defaults back
1" "$RC|$(sed 's|/defaults/[^ ]*|/defaults|' <<<"$OUT")" "or that it could not be put back"

print_summary
