#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The checks of a machine that lacks what they ask, or that is in an unusual
# state: a report still says what is so, and never calls the unknown healthy.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# How a report prints one line, in short; the marks are doctor's three.
say='_ok() { echo "ok|$1|$2"; }; _warn() { echo "warn|$1|$2"; }; _fail() { echo "fail|$1|$2"; }'

test_start "a_check_that_this_installation_lacks_is_named"
mkdir -p "$WORK/part/plugins/doctor/libexec" "$WORK/part/plugins/security/libexec" "$WORK/part/lib"
ln -s "$REPO_ROOT/lib/dot" "$WORK/part/lib/dot"
trace_copy "$REPO_ROOT/plugins/doctor/libexec/doctor-unified.sh" "$WORK/part/plugins/doctor/libexec/doctor-unified.sh"
RC=0
OUT="$(NO_COLOR=1 "$BASH" "$WORK/part/plugins/doctor/libexec/doctor-unified.sh" --benchmark 2>&1)" || RC=$?
assert_equals "1" "$RC" "it fails"
assert_contains "Script not found" "$OUT" "and says why"
assert_contains "tests/benchmark.sh" "$OUT" "with the file"

test_start "json_has_no_headings"
with_functions plugins/doctor/libexec/health.sh _health_title 'JSON_OUTPUT=true UI_ENABLED=0; _health_title ui_header bold plain; JSON_OUTPUT=false; _health_title ui_header bold plain'
assert_equals "0|bold" "$RC|$OUT" "and words have them"

test_start "hooks_that_cannot_be_wired_are_a_warning"
with_functions plugins/doctor/libexec/diagnose.sh _doctor_agent_hooks "$say"'; mkdir .claude; SCRIPT_DIR=here; bash() { [[ "$2" != unwired ]] || return 1; }; _doctor_agent_hooks'
assert_equals "0|warn|agent hooks|not all wired; dot cli hook install says why" "$RC|$OUT" "not a pass"

test_start "a_busy_machine_is_not_timed"
with_functions plugins/doctor/libexec/diagnose/performance.sh _doctor_perf_startup_latency "$say"'; _toolchain_installing() { :; }; hyperfine() { echo timed; }; bash() { echo timed; }; _doctor_perf_startup_latency'
assert_equals "0|ok|startup latency|not measured while the setup is still installing" "$RC|$OUT" "and the report says so"

test_start "an_unknown_package_count_is_not_nought"
with_functions plugins/doctor/libexec/diagnose/platform.sh "_doctor_mac_memory _doctor_mac_packages _doctor_detect_macos" '_arch=arm64; command() { return 1; }
  sw_vers() { echo 15.0; }; sysctl() { echo 0; }; system_profiler() { :; }; vm_stat() { :; }; _doctor_detect_macos 2>/dev/null; echo "$_os, packages: $_packages"'
assert_equals "0|macOS 15.0, packages: n/a" "$RC|$OUT" "on a Mac without Homebrew"

test_start "a_homebrew_that_fails_does_not_end_the_report"
with_functions plugins/doctor/libexec/diagnose/platform.sh "_doctor_mac_memory _doctor_mac_packages _doctor_detect_macos" 'set -euo pipefail; _arch=arm64; brew() { return 1; }
  sw_vers() { echo 15.0; }; sysctl() { echo 0; }; system_profiler() { :; }; vm_stat() { :; }; _doctor_detect_macos 2>/dev/null; echo "$_os, packages: $_packages"'
assert_equals "0|macOS 15.0, packages: 0 (brew)" "$RC|$OUT" "it counts nothing"

test_start "a_file_that_hides_our_profile_from_bash_is_named"
hides='_doctor_login_bash; echo "export A=1 # not .bashrc" >.bash_login; _doctor_login_bash; echo ". ~/.bashrc" >.bash_profile; _doctor_login_bash; echo "# . ~/.bashrc" >.bash_profile; _doctor_login_bash'
with_functions plugins/doctor/libexec/diagnose/platform.sh _doctor_login_bash "$say"'; pretty_path() { echo "~/${1##*/}"; }; '"$hides"
assert_equals "0|warn|login bash|~/.bash_login hides ~/.profile, so a new bash may not find dot; add this line to it: . ~/.profile
warn|login bash|~/.bash_profile hides ~/.profile, so a new bash may not find dot; add this line to it: . ~/.profile" "$RC|$OUT" "the first one there, unless it reads ours"

test_start "a_windows_folder_is_called_slow"
with_functions plugins/doctor/libexec/diagnose/platform.sh _doctor_check_wsl "$say"'; PWD=/mnt/c/work; _doctor_check_wsl; PWD=/home/a/mnt/c; _doctor_check_wsl'
assert_contains "warn|WSL filesystem|/mnt causes IO latency" "$OUT" "under /mnt"
assert_contains "ok|WSL filesystem|native" "$OUT" "and one with mnt further down is not"

test_start "the_repair_of_the_agent_watch_is_named"
with_lib plugins/doctor/libexec/diagnose/jobs.sh '_job_repair dot-ai-watch x; echo; _job_repair other "dot config apply"'
assert_equals "0|dot ai status --watch service on
dot config apply" "$RC|$OUT" "not the general one"

test_start "a_missing_server_list_is_left_to_the_report"
with_functions plugins/mcp/libexec/mcp-doctor.sh _mcp_find_config 'MCP_CONFIG="$HOME/none" SCRIPT_DIR="$HOME"; dot_source_tree() { echo "$HOME/tree"; }
  _mcp_find_config; echo "${MCP_CONFIG#"$HOME/"}"; mkdir -p tree/dot_config/claude; : >tree/dot_config/claude/mcp_servers.json; _mcp_find_config; echo "${MCP_CONFIG#"$HOME/"}"'
assert_equals "0|none
tree/dot_config/claude/mcp_servers.json" "$RC|$OUT" "and one in the source is found"

test_start "tools_that_were_not_compared_are_no_pass"
tools='_mcp_section() { :; }; log_success() { echo "ok|$1|$2"; }; log_warn() { echo "warn|$1|$2"; }; log_fail() { echo "fail|$1|$2"; }
  MCP_TOOLS_RECORD=r JSON_VALID=1 MCP_CONFIG=c SCRIPT_DIR=s REPO_ROOT=t'
with_lib plugins/mcp/libexec/mcp-doctor/tools.sh "$tools"'; command() { return 1; }; _mcp_check_tools'
assert_equals "0|warn|Tools|not compared: this needs python3" "$RC|$OUT" "without Python"
with_lib plugins/mcp/libexec/mcp-doctor/tools.sh "$tools"'; python3() { return 3; }; _mcp_check_tools'
assert_equals "0|fail|Tools|could not be compared" "$RC|$OUT" "with a comparison that breaks"
with_lib plugins/mcp/libexec/mcp-doctor/tools.sh "$tools"'; python3() { printf "ok\ta\tsame\nwarn\tb\tnew tool\nchanged\tc\tother text\n"; }; _mcp_check_tools'
assert_equals "0|ok|a|same
warn|b|new tool
fail|c|other text" "$RC|$OUT" "and each server gets its own level"

test_start "strict_makes_a_warning_a_failure"
with_functions plugins/mcp/libexec/mcp-doctor.sh "log_warn _mcp_summary_status" 'JSON_MODE=1; for STRICT_MODE in 0 1; do Errors=0 Warnings=0; _mcp_summary_status; echo "$SUMMARY_STATUS"; log_warn a b; _mcp_summary_status; echo "$SUMMARY_STATUS"; done'
assert_equals "0|healthy
warning
healthy
failed" "$RC|$OUT" "and nothing else"

test_start "a_shell_without_a_target_has_the_general_one"
with_functions plugins/doctor/libexec/perf.sh "shell_target_for invoke_shell" 'TARGET_MS=77; shell_target_for elvish; shell_target_for bash; rc=0; invoke_shell elvish || rc=$?; echo "$rc"'
assert_equals "0|77
60
1" "$RC|$OUT" "and is not started"
with_functions plugins/doctor/libexec/perf.sh _perf_component 'now=(5 47); i=0; _perf_now_ms() { REPLY="${now[i++]}"; }; ui_kv() { echo "$1=$2"; }; UI_ENABLED=1; _perf_component git true'
assert_equals "0|git=42ms" "$RC|$OUT" "a part is shown as the rest is"

test_start "a_system_without_a_release_file_says_its_kernel"
trace_moved "$REPO_ROOT/defaults/.chezmoitemplates/functions/system/sysinfo.sh" "$WORK/sysinfo.sh" /etc/os-release "$WORK/none"
with_sysinfo='uptime() { echo up 1 day; }; _sysinfo_collect_linux_hardware() { :; }; SHELL=/bin/bash; _sysinfo_collect_linux; [[ "$os" == "$(uname -s)" ]] && echo "$uptime"'
OUT="$("$BASH" -c '. "$1"; eval "$2"' _ "$WORK/sysinfo.sh" "$with_sysinfo" 2>&1)"
assert_equals "1 day" "$OUT" "on Linux"

# ── the security score ───────────────────────────────────────────────────────
points='add_points() { echo "$2/$3 $4"; }; section() { :; }; '
test_start "gpg_is_not_asked_where_it_has_no_folder"
gpg='gpg() { echo "sec x"; mkdir -p .gnupg; }; _out_has() { "${@:2}" >/dev/null; }; git() { :; }; '
with_functions plugins/security/libexec/security-score.sh _check_signing_key "$points$gpg"'_check_signing_key; ls -A; mkdir .gnupg; _check_signing_key'
assert_equals "0|3/10 Signing key configured
10/10 Signing key configured (GPG)" "$RC|$OUT" "as it would make one"

test_start "one_sign_of_an_encrypted_disk_is_enough"
disk='SYSFS="$HOME/sys"; _out_has() { [[ "$1" == "${seen:-}" ]]; }; lspci() { :; }; _is_virtual_machine() { return 1; }; '
with_functions plugins/security/libexec/security-score.sh _check_disk_linux "$points$disk"'_check_disk_linux; seen=crypt _check_disk_linux
  mkdir -p sys/block/dm-0/dm; echo CRYPT-LUKS2-x >sys/block/dm-0/dm/uuid; _check_disk_linux'
assert_equals "0|0/10 Disk encryption
10/10 Disk encryption (LUKS)
10/10 Disk encryption (LUKS)" "$RC|$OUT" "what lsblk says, or what the kernel does"

test_start "a_secret_in_the_checkout_costs_points"
# secret_points LINE: the points for a checkout with LINE in one of its files.
secret_points() {
  LINE="$1" with_functions plugins/security/libexec/security-score.sh check_secrets "$points"'SCRIPT_DIR="$HOME/co/plugins/doctor/libexec"
    mkdir -p "$SCRIPT_DIR"; printf "%s\n" "$LINE" >co/a.sh; dot_source_tree() { echo "$1"; }; check_secrets | sed -n 1p'
}
secret_points 'a=1'
assert_equals "0|5/5 No hardcoded secrets" "$RC|$OUT" "none without one"
secret_points 'token="made-up"'
assert_equals "0|0/5 No hardcoded secrets" "$RC|$OUT" "all of them for a value in quotes"

test_start "version_locks_are_those_of_the_release_it_is_in"
with_lib tests/framework/assertions.sh 'unset DOTFILES_DIR; mise="$HOME/installs/github-sebastienrousseau-dotfiles"; mkdir -p "$mise"; ln -s "$ROOT" "$mise/1.0.0"
  "$BASH" "$mise/1.0.0/plugins/tool/libexec/version-locks.sh"'
assert_equals "0" "$RC" "in an install by mise, with no checkout in the home"
assert_contains "Version Locks" "$OUT" "they are shown"

test_start "the_tree_that_was_applied_is_the_one_looked_at"
with_functions plugins/doctor/libexec/health.sh _health_git_tree 'SCRIPT_DIR="$HOME"; check() { echo "$2|${3:-}"; }; dot_source_is_mise() { return 1; }
  git() { [[ "$2" != "$HOME/applied" ]] || echo " M file"; }; mkdir -p applied/.git; dot_applied_tree() { echo "$HOME/applied"; }
  _health_git_tree; dot_applied_tree() { return 1; }; _health_git_tree'
assert_equals "0|pass|1 local change(s)
warn|Not a git repo" "$RC|$OUT" "and ~/.dotfiles only where none is known"

test_start "a_command_just_within_its_limit_is_not_over_it"
with_functions benches/dot_command_bench.sh 'look_again still_over' 'runner_pct() { echo 200; }; _pct_text() { echo 2.00x; }; measure_ms() { echo "$1 9"; }
  still_over 100 x 0 50 || echo " within"; still_over 101 x 0 50 && echo " over"'
assert_equals "0|then 100ms, with 100ms allowed at 2.00x within
then 101ms, with 100ms allowed at 2.00x; then 101ms, with 100ms allowed at 2.00x over" "$RC|$OUT" "one more millisecond is, when it is so in both looks"

print_summary
