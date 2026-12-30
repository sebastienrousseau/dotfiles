#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034 # code for other shells; SANDBOX_ENV is cli_sandbox.sh's
# What the ai, agent and session plugins do on the paths a good day never
# takes: a store that cannot be written, a runtime that refuses, a tool that
# has no installer here. Every program they call is a stand-in.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

# code LIBRARY... -- CODE: CODE after the SDK and the libraries of plugins/.
code() {
  local load='source "$1/lib/dot/sdk.sh"; '
  while [[ "$1" != -- ]]; do
    load+="source \"\$1/plugins/$1\"; "
    shift
  done
  RC=0
  OUT="$(env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" TMPDIR="$WORK" NO_COLOR=1 TERM=dumb WORK="$WORK" DOTFILES_DIR="$REPO_ROOT" \
    ${COV_ENV[@]+"${COV_ENV[@]}"} "$BASH" -c "set -euo pipefail; $load$2" _ "$REPO_ROOT" 2>&1 </dev/null)" || RC=$?
}
STATE="$SANDBOX_HOME/.local/state/dot"

test_start "a_session_that_cannot_be_saved_still_starts"
sandbox_stub herdr-core <<'EOF'
echo "hc $*" >>"$WORK/calls"
case "$1" in
  ls) cat "$WORK/live" ;;
  kill) exit 7 ;;
esac
EOF
echo '{"terminals":[]}' >"$WORK/live"
SANDBOX_ENV=(DOT_RUNTIME=hc)
mkdir -p "$STATE/session"
: >"$STATE/session/saved"
sandbox_dot session new web --cwd /srv
assert_equals 0 "$RC" "it is started"
assert_contains "Started web (on hc)" "$OUT" "and says so"
assert_contains "could not be saved for dot session restore" "$ERR" "with what will not work"
rm "$STATE/session/saved"

test_start "a_session_that_does_not_stop_is_not_forgotten"
mkdir -p "$STATE/session/saved"
printf '/srv\0' >"$STATE/session/saved/web"
echo '{"terminals":[{"address":"t1","name":"web"}]}' >"$WORK/live"
sandbox_dot session stop web
assert_equals 7 "$RC" "the runtime's own status"
assert_file_exists "$STATE/session/saved/web" "it can still be restored"

test_start "an_empty_record_is_named"
: >"$STATE/session/saved/web"
echo '{"terminals":[]}' >"$WORK/live"
sandbox_dot session restore web --yes
assert_equals 1 "$RC" "nothing is started"
assert_contains "its record is empty: dot session stop web forgets it" "$OUT$ERR" "and it says what to do"
SANDBOX_ENV=()

test_start "agent_words_that_do_not_exist"
sandbox_dot agent mode set ask --bogus
assert_equals 64 "$RC" "an option of agent mode set"
assert_contains "--bogus" "$OUT$ERR" "is named"
RC=0
OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$SANDBOX_HOME" PATH="$WORK/base" "$BASH" "$REPO_ROOT/plugins/agent/libexec/skill.sh" bogus 2>&1)" || RC=$?
assert_equals 64 "$RC" "a word of agent skill"
assert_contains "dot agent skill list|check|install" "$OUT" "gets the words there are"

test_start "a_replay_runs_as_the_first_run_did"
for was in on no-network off; do
  printf '{"env":{"sandbox":"%s"}}\n' "$was" >"$WORK/checkpoint"
  code agent/libexec/sandbox.sh -- 'dot_sandbox_flag() { echo "flag $1"; }; _agent_sandbox_replay "$WORK/checkpoint"'
  case "$was" in on) want="flag --sandbox" ;; no-network) want="flag --no-network" ;; *) want="" ;; esac
  assert_equals "0|$want" "$RC|$OUT" "sandbox: $was"
done

test_start "agent_without_the_dotfiles_source"
code agent/libexec/agent.sh -- '_dot_find_source() { REPLY=""; }; _agent_repo_root'
assert_equals "1|Dotfiles source not found. [dot.cli.E0008]" "$RC|$OUT" "it says what is missing"

test_start "a_pause_that_does_not_hold_is_a_failure"
code agent/libexec/agent.sh agent/libexec/incident.sh -- '
  _inc_list() { :; }; _inc_folder() { echo "$WORK/evidence"; }; _inc_boxed() { echo false; }; _inc_cwd() { echo /; }
  _inc_pause() { :; }; _inc_running() { echo 4242; }; _agent_current_profile() { echo ask; }
  dot_agent_session_log() { echo "logged $1 $3"; }
  INC_AGENTS="" INC_PROCS="" INC_TARGETS=("4242	claude	now"); _inc_suspend ""'
assert_equals 1 "$RC" "a process that runs on: $OUT"
assert_contains "Still running 4242" "$(tr -s ' ' <<<"$OUT")" "is named"
assert_contains "logged suspend failed" "$OUT" "and the log says failed"

test_start "what_an_update_did_for_each_tool"
code ai/libexec/ai/ai-provision.sh -- 'for s in 0 2 1; do ai_update_report "tool$s" "$s"; done'
assert_contains "✓ tool0 the vendor's current release is installed" "$(tr -s ' ' <<<"$OUT")" "done"
assert_contains "tool2 skipped" "$(tr -s ' ' <<<"$OUT")" "not possible here"
assert_contains "✗ tool1 update failed" "$(tr -s ' ' <<<"$OUT")" "failed"

test_start "a_global_pin_that_stays_is_named"
mkdir -p "$SANDBOX_HOME/.config/mise/conf.d"
printf '[tools]\n"npm:x" = "1"\n' >"$SANDBOX_HOME/.config/mise/conf.d/00-dotfiles.toml"
printf '[tools]\n"npm:x" = "0"\n' >"$SANDBOX_HOME/.config/mise/config.toml"
sandbox_stub mise <<<'echo "mise $*" >>"$WORK/calls"; exit "$(cat "$WORK/mise-rc")"'
echo 1 >"$WORK/mise-rc"
code ai/libexec/ai/ai-provision.sh -- '_ai_drop_global_pin npm:x'
assert_equals 0 "$RC" "the update goes on"
assert_contains "which outranks conf.d: mise unuse -g npm:x" "$OUT" "with the command that ends it"
echo 0 >"$WORK/mise-rc"
code ai/libexec/ai/ai-provision.sh -- '_ai_drop_global_pin npm:x'
assert_equals "" "$OUT" "nothing to say once mise took it out"
assert_equals "mise unuse -g --no-prune npm:x" "$(tail -1 "$WORK/calls")" "and kept the install"

test_start "a_vendor_installer_with_and_without_gum"
echo 'echo installed' >"$WORK/installer"
sandbox_stub gum <<<'echo "gum $*" >>"$WORK/calls"; exit "$(cat "$WORK/mise-rc")"'
code ai/libexec/ai/ai-install.sh -- 'ui_motion_ok() { :; }; cp "$WORK/installer" "$WORK/one"; _ai_run_vendor_installer Goose "$WORK/one" sh -e'
assert_contains "Goose installed" "$(tr -s ' ' <<<"$OUT")" "gum shows it"
assert_equals "gum spin --spinner dot --title Installing Goose (native installer) -- sh -e $WORK/one" "$(tail -1 "$WORK/calls")" "and runs the installer"
echo 1 >"$WORK/mise-rc"
code ai/libexec/ai/ai-install.sh -- 'ui_motion_ok() { :; }; cp "$WORK/installer" "$WORK/one"; _ai_run_vendor_installer Goose "$WORK/one" sh'
assert_equals 0 "$RC" "a failure is not fatal"
assert_contains "Goose install failed (continuing)" "$(tr -s ' ' <<<"$OUT")" "but said"
assert_file_not_exists "$WORK/one" "the installer is deleted"
code ai/libexec/ai/ai-install.sh -- 'download_verified_script() { :; }; sh() { return 1; }; install_perplexity_native'
assert_equals 0 "$RC" "Perplexity's own route is the same"
assert_contains "Perplexity CLI install failed (continuing)" "$(tr -s ' ' <<<"$OUT")" "and says so"

test_start "after_an_apply_a_tool_without_an_installer_is_said_so"
code ai/libexec/hooks/on-apply.sh -- '_ai_tool_present() { return 1; }; ai_install_method() { return 1; }; _on_apply_scan; echo "missing: ${#_missing[@]}"'
assert_contains "not installed (no installer for this platform)" "$OUT" "it is listed"
assert_contains "missing: 0" "$OUT" "but not offered"

test_start "mcp_doctor_is_the_default_of_dot_ai_mcp"
code ai/libexec/ai/ai-commands.sh -- 'run_script() { echo "$*"; }; cmd_ai_mcp; cmd_ai_mcp doctor --json'
assert_equals "scripts/diagnostics/mcp-doctor.sh MCP doctor
scripts/diagnostics/mcp-doctor.sh MCP doctor --json" "$OUT" "with its options"

test_start "the_cockpit_opens_on_a_terminal"
sandbox_stub dot-ai-tui <<<'echo COCKPIT'
cat >"$WORK/terminal.py" <<'EOF'
import os, pty, sys
sys.exit(os.waitstatus_to_exitcode(pty.spawn(sys.argv[1:], lambda fd: os.read(fd, 1024))))
EOF
cockpit() {
  env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" TERM=dumb DOTFILES_DIR="$REPO_ROOT" ${COV_ENV[@]+"${COV_ENV[@]}"} "$@" python3 "$WORK/terminal.py" \
    "$BASH" -c 'source "$1/lib/dot/sdk.sh"; source "$1/plugins/ai/libexec/ai/ai-commands.sh"; cmd_ai_status() { echo ROSTER; }; _ai_cockpit' _ "$REPO_ROOT" </dev/null | tr -d '\r'
}
assert_equals "COCKPIT" "$(cockpit)" "when it is built"
assert_equals "ROSTER" "$(cockpit DOTFILES_NO_TUI=1)" "unless it is switched off"

test_start "a_bill_of_materials_without_the_lock"
code agent/libexec/aibom.sh -- 'resolve_chezmoi_source_dir() { echo "$WORK/nowhere"; }; bom_known'
assert_equals "0|{}" "$RC|$OUT" "nothing is known of the servers, which is no error"

print_summary
