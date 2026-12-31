#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Steps that other code builds on, when what they need is not there: each one
# fails or says so. The mutation run planted these faults and no test noticed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── what is kept safe ────────────────────────────────────────────────────────
test_start "nothing_is_encrypted_without_a_key"
with_functions plugins/secret/libexec/seal.sh seal 'AGE_KEY=k; rc=0; age-keygen() { return 1; }; age() { echo "age ran"; }
  echo secret | seal || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails, or an empty file would pass for the secret"

test_start "nothing_is_replaced_that_cannot_be_saved"
with_functions plugins/cli/libexec/registry/registry-change.sh "_registry_there _registry_install_save" '_registry_state_dir() { echo state; }
  _registry_change_edited() { echo mine; }; _registry_copy() { echo copied; }; mktemp() { return 1; }; rc=0; echo x >mine; _registry_install_save root name || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails without a folder for the copies"

test_start "an_agent_does_not_start_where_it_cannot_enter"
with_functions lib/dot/agent-sandbox.sh _sbx_workspace 'SBX_WS="$HOME"; SBX_WRITE=(); _sbx_resolve() { return 1; }; _sbx_err() { echo "$1"; }
  _sbx_holds_home() { return 1; }; rc=0; _sbx_workspace || rc=$?; echo "$rc ${#SBX_WRITE[@]}"'
assert_equals "0|cannot enter $H
1 0" "$RC|$OUT" "and may write nowhere"

test_start "a_session_is_not_kept_where_no_file_can_be_made"
with_functions plugins/session/libexec/saved.sh saved_keep '_saved_dir() { echo saved; }; mktemp() { return 1; }; rc=0; saved_keep work . top || rc=$?; echo "$rc"; ls saved'
assert_equals "0|1" "$RC|$OUT" "it fails, and leaves nothing"
with_functions plugins/session/libexec/saved.sh saved_keep '_saved_dir() { echo saved; }; mv() { return 1; }; rc=0; saved_keep work . top || rc=$?; echo "$rc"; ls -A saved'
assert_equals "0|1" "$RC|$OUT" "nor half of one"

test_start "a_copy_that_cannot_be_read_is_not_in_a_list"
with_functions lib/dot/generations.sh _dot_gen_old_manifest '_dot_gen_mode() { echo 644; }; _dot_gen_type() { echo file; }; _dot_gen_sum() { return 1; }; _DOT_GEN_META=m
  mkdir old; echo x >old/a; rc=0; _dot_gen_old_manifest "$HOME/old" >list || rc=$?; echo "$rc"; cat list'
assert_equals "0|1" "$RC|$OUT" "so the list is not taken for a whole one"
with_functions lib/dot/generations.sh _dot_gen_old_manifest '_dot_gen_mode() { return 1; }; _dot_gen_type() { echo file; }; _dot_gen_sum() { echo 0; }; _DOT_GEN_META=m
  mkdir old; echo x >old/a; rc=0; _dot_gen_old_manifest "$HOME/old" >list || rc=$?; echo "$rc"; cat list'
assert_equals "0|1" "$RC|$OUT" "nor one without the permissions of a file"

test_start "init_applies_only_when_it_was_asked_and_cloned"
init='_init_aside() { :; }; _init_other_source() { :; }; ui_info() { :; }; ui_ok() { echo done; }; ui_err() { echo "$2"; }; chezmoi() { return "$CLONE"; }; _init_apply() { echo applied; }; '
with_functions plugins/config/libexec/init.sh _init_run "$init"'CLONE=0; _init_run url src 0; _init_run url src 1; CLONE=3; _init_run url src 1 || echo "$?"'
assert_equals "0|done
applied
done
chezmoi exited 3
3" "$RC|$OUT" "a failed clone is applied by nobody"
with_functions plugins/config/libexec/init.sh _init_run "$init"'ui_info() { [[ "$1" != Kept ]] || echo "$2"; }; CLONE=0; _init_run url src 0; _init_aside() { echo old; }; _init_run url src 0'
assert_equals "0|done
what was in src is now in old
done" "$RC|$OUT" "what was moved aside is named, when there was something"

# ── checks ───────────────────────────────────────────────────────────────────
test_start "a_list_that_find_could_not_finish_is_none"
with_functions plugins/security/libexec/policy-files.sh _found_files 'REPO_ROOT=. LIST=list; find() { return 1; }; rc=0; _found_files x || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "the policy check hears of it"

test_start "each_result_of_a_policy_check_is_in_the_audit_log"
with_functions plugins/security/libexec/enforce-policies.sh "passed failed skipped" 'ui_ok() { :; }; ui_fail() { :; }; ui_warn() { :; }; log() { echo "$*"; }
  passed one; failed two; skipped three'
assert_equals "0|INFO one
WARN two
WARN three" "$RC|$OUT" "beside its row on the screen"

test_start "the_policy_names_a_tool_only_when_it_is_missing"
mkdir -p "$WORK/tools"
printf '#!/bin/sh\n' | tee "$WORK/tools/shellcheck" >"$WORK/tools/opa"
chmod +x "${WORK:?}/tools/shellcheck" "${WORK:?}/tools/opa"
OUT="$(HOME="$WORK" NO_COLOR=1 PATH="$WORK/tools:$PATH" "$BASH" "$REPO_ROOT/plugins/security/libexec/policy-show.sh" 2>&1)"
assert_contains "Secrets scanning" "$OUT" "the checks are shown"
assert_not_contains "is not installed" "$OUT" "and with every tool there is nothing to say"

test_start "the_other_checks_of_the_manual_run_after_one_that_could_not"
with_functions tools/docs/check-manual.sh check_links 'log() { :; }; fail() { echo "$1"; }; MANUAL_DIR=m; find() { return 1; }; check_links; echo next'
assert_equals "0|the pages could not all be listed, so the link check is not complete
next" "$RC|$OUT" "the failure is counted, not the end"

test_start "a_script_that_cannot_be_read_has_no_preamble"
with_functions tools/ci/check-shell-preamble.sh check_one 'echo x >s.sh; head() { return 1; }; rc=0; check_one s.sh || rc=$?; echo "$rc"'
assert_equals "0|CANNOT READ: s.sh
1" "$RC|$OUT" "it is named, and the check fails"

test_start "a_job_without_its_program_is_a_finding"
with_functions plugins/doctor/libexec/diagnose/jobs.sh _job_program '_job_fail() { echo "$1 $2"; }; pretty_path() { echo "$1"; }; _job_repair() { echo "$2"; }
  provision_state_dir() { echo state; }; provision_running() { return 1; }
  rc=0; _job_program nightly /gone || rc=$?; echo "$rc"; _job_program nightly "$BASH"; _job_program nightly ""'
assert_equals "0|nightly does nothing: its program is gone (/gone). Repair: dot config apply
1" "$RC|$OUT" "one that has it, or needs none, is not"

test_start "a_tool_is_asked_once_when_it_answers"
with_functions plugins/doctor/libexec/smoke-test.sh verify_cmd 'declare -i passed=0 failed=0; check_cmd() { :; }; ui_ok() { echo "ok $1"; }; ui_fail() { echo "$1 $2"; }
  tool() { echo "$1" >>asked; [[ "$1" == "$KNOWS" ]] && echo "tool 1"; }
  KNOWS=--version; verify_cmd tool "tool 1"; KNOWS=version; verify_cmd tool "tool 1"; KNOWS=none; verify_cmd tool "tool 1"; tr "\n" " " <asked'
assert_equals "0|ok tool
ok tool
tool output mismatch
--version --version version --version version " "$RC|$OUT" "and another way when it does not"

# ── words and files ──────────────────────────────────────────────────────────
test_start "last_leaves_a_terminal_name_to_the_system"
with_lib defaults/.chezmoitemplates/functions/misc/last.sh 'command() { echo "command $*"; }; last tty5'
assert_equals "0|command last tty5" "$RC|$OUT" "though it ends in a number"

test_start "a_list_of_themes_says_whose_it_is"
with_functions plugins/theme/libexec/rebuild-themes.sh _rt_header 'SHIPPED=true; _rt_header | sed -n 2p; SHIPPED=false; _rt_header | sed -n 1p'
assert_equals "0|# Theme Manifest — Auto-generated from wallpaper dominant colors
# Your own themes, made from your wallpapers by \`dot theme rebuild\`, which" "$RC|$OUT" "ours, or yours"

test_start "status_without_a_source_shows_no_git"
status='log_step() { :; }; log_info() { echo "$1"; }; log_success() { echo "$1"; }; log_warn() { echo "$1"; }; dot_gen_pending() { :; }; list_backups() { echo backups; }
  chezmoi() { :; }; git() { echo 1a2b; }; ROLLBACK_LOG=none; '
with_functions plugins/doctor/libexec/rollback.sh show_status "$status"'mkdir plain; DOTFILES_SOURCE="$HOME/plain"; show_status || :'
assert_not_contains "Git" "$OUT" "a release that mise installed has no history"
assert_contains "backups" "$OUT" "and the rest is shown"
with_functions plugins/doctor/libexec/rollback.sh show_status "$status"'mkdir -p clone/.git; DOTFILES_SOURCE="$HOME/clone"; show_status || :'
assert_contains "Git commit: 1a2b" "$OUT" "a checkout has"

test_start "a_bench_case_gets_one_commit_to_go_back_to"
with_functions benches/changing-cases.sh before_do_doctor_restore 'WORKSHOP="$HOME" GIT_CONFIG_GLOBAL=/dev/null; export GIT_CONFIG_GLOBAL; mkdir source; echo x >source/CLAUDE.md
  before_do_doctor_restore; before_do_doctor_restore; git log --format=%s; git ls-files'
assert_equals "0|probe
CLAUDE.md" "$RC|$OUT" "and no second one"

print_summary
