#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The security commands when the system gives a rare answer: a setting that
# does not hold, a secret that cannot be read, a key that is not there. None of
# them may sound like a pass.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── settings read back ───────────────────────────────────────────────────────
judged='source "$ROOT/lib/dot/platform.sh"; sec() { SEC_VALUES=() SEC_STATUS="" SEC_DETAIL=""; "$@"; printf "%s: %s\n" "$SEC_STATUS" "$SEC_DETAIL"; };'
test_start "a_firewall_with_a_hidden_zone_is_unknown"
with_lib plugins/security/libexec/settings.sh "$judged"'
  _sec_ask() { [[ "$2" == --state ]] && echo running || true; }; sec _sec_firewalld'
assert_equals "0|unknown: firewalld is running; its default zone needs root to read" "$RC|$OUT" "never a pass"

test_start "a_mac_that_locks_late_says_when"
mac='_sec_ask() { echo 240; }; sysadminctl() { :; }
  dot_bounded() { echo "x [1:2] screenLock delay is $DELAY seconds" >&2; }'
with_lib plugins/security/libexec/settings.sh "$judged$mac; DELAY=300.000000; sec _sec_lock_macos"
assert_equals "0|fail: the screen locks after 540 seconds; 300 or less is what apply sets" "$RC|$OUT" "both waits are added"
with_lib plugins/security/libexec/settings.sh "$judged$mac; DELAY=5; sec _sec_lock_macos"
assert_equals "0|pass: the screen locks after 245 seconds" "$RC|$OUT" "and a short one passes"

test_start "one_setting_shows_what_was_read"
with_functions plugins/security/libexec/settings-show.sh show_row 'source "$ROOT/lib/dot/ui.sh"; ui_init
  SEC_STATUS=pass SEC_DETAIL=fine SEC_VALUES=(zone=public); show_row firewall 1; show_row firewall 0'
assert_equals "0|2|1" "$RC|$(grep -c 'firewall.*fine' <<<"$OUT")|$(grep -c 'zone.*public' <<<"$OUT")" "its values, when they are asked for"

with_functions plugins/security/libexec/settings-show.sh show_known 'security_settings() { echo firewall dns; }
  dot_usage_error() { echo "$1"; exit 64; }; show_known all; show_known dns; show_known fire'
assert_equals "64|unknown setting 'fire'" "$RC|$OUT" "and a name that is none is refused"

test_start "a_mac_that_does_not_lock_says_what_to_do_by_hand"
mkdir -p "$WORK/mac"
printf '#!/bin/sh\n' >"$WORK/mac/defaults"
printf '#!/bin/sh\necho "screenLock is off" >&2\n' >"$WORK/mac/sysadminctl"
chmod +x "$WORK/mac/defaults" "$WORK/mac/sysadminctl"
RC=0
OUT="$(HOME="$WORK" PATH="$WORK/mac:$PATH" _DOT_PLATFORM_ID=macos DOTFILES_LOCK=1 NO_COLOR=1 \
  "$BASH" "$REPO_ROOT/plugins/security/libexec/lock-screen.sh" 2>&1)" || RC=$?
assert_equals "1" "$RC" "it fails"
assert_contains "System Settings, Lock Screen: require the password" "$OUT" "and names the place"

# ── secrets ──────────────────────────────────────────────────────────────────
G="$WORK/governed"
mkdir -p "$G/scripts/diagnostics" "$G/plugins/secret/libexec/secret"
git -c init.defaultBranch=main init -q "$G"
trace_copy "$REPO_ROOT/plugins/secret/libexec/secret-governance.sh" "$G/plugins/secret/libexec/secret-governance.sh"
cat >"$G/plugins/secret/libexec/secret/secrets_provider.sh" <<'PROVIDER'
dot_secrets_index_list() { echo LOCKED_KEY; }
dot_secrets_get() { return 1; }
PROVIDER
echo "a line" >"$G/notes.txt"
git -C "$G" add notes.txt
# govern [PATH-PREFIX]: run the check as the hook does.
govern() {
  RC=0
  OUT="$(cd "$G" && PATH="${1:+$1:}$PATH" DOTFILES_SECRETS_STRICT_MODE=1 "$BASH" plugins/secret/libexec/secret-governance.sh 2>&1)" || RC=$?
}
test_start "a_managed_secret_that_cannot_be_read_stops_the_commit"
govern
assert_equals "1" "$RC" "it fails"
assert_contains "the managed secret LOCKED_KEY could not be read, so it was not looked for" "$OUT" "and names the secret"

test_start "a_git_that_does_not_answer_stops_the_commit"
mkdir -p "$WORK/nogit"
printf '#!/bin/sh\nexit 128\n' >"$WORK/nogit/git"
chmod +x "$WORK/nogit/git"
govern "$WORK/nogit"
assert_equals "1" "$RC" "it fails"
assert_contains "git could not list the staged files, so nothing can be said about them" "$OUT" "and says that nothing was checked"

test_start "scripts_that_cannot_be_listed_are_not_called_valid"
listed='log() { :; }; have_tool() { :; }; _none_found() { echo "none found"; }; rc=0'
with_functions plugins/security/libexec/enforce-policies.sh validate_shell_scripts "$listed"'; list_files() { return 1; }; validate_shell_scripts || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails"

test_start "files_that_cannot_be_listed_are_not_called_harmless"
with_functions plugins/security/libexec/enforce-policies.sh "check_sensitive_files" "$listed"'; list_files() { return 1; }; check_sensitive_files || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails"

# ── the disclosure key ───────────────────────────────────────────────────────
test_start "a_missing_disclosure_key_is_an_error"
mkdir -p "$WORK/nokey/scripts/security"
trace_copy "$REPO_ROOT/scripts/security/check-disclosure-key-expiry.sh" "$WORK/nokey/scripts/security/check-disclosure-key-expiry.sh"
RC=0
OUT="$("$BASH" "$WORK/nokey/scripts/security/check-disclosure-key-expiry.sh" 2>&1)" || RC=$?
assert_equals "2|::error::no public key at $WORK/nokey/docs/security/security-pubkey.asc" "$RC|$OUT" "with a status of its own"

test_start "a_scan_of_files_that_cannot_be_listed_finds_no_all_clear"
with_functions plugins/security/libexec/enforce-policies.sh scan_secrets "$listed"'; _scan_gitleaks() { :; }; list_files() { return 1; }; scan_secrets || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails"

test_start "what_a_check_finds_is_on_the_screen_and_in_the_log"
with_functions plugins/security/libexec/enforce-policies.sh "log failed" 'LOG_FILE=log; ui_fail() { echo "shown: $1"; }; failed "a finding"; sed "s/.*UTC\] //" log'
assert_equals "0|shown: a finding
[WARN] a finding" "$RC|$OUT" "in both"

test_start "a_reporter_that_is_not_installed_is_not_stopped"
reporter='security_try() { echo "$*"; }; rc=0; stop_reporter apport.service || rc=$?; echo "$rc"'
with_functions plugins/security/libexec/telemetry-kill.sh stop_reporter '_sec_unit() { echo absent; }; '"$reporter"
assert_equals "0|1" "$RC|$OUT" "and is told apart from one that was"
with_functions plugins/security/libexec/telemetry-kill.sh stop_reporter '_sec_unit() { echo off; }; '"$reporter"
assert_equals "0|sudo systemctl disable --now apport.service
0" "$RC|$OUT" "an installed one is, though it is off now"

# ── the backup ───────────────────────────────────────────────────────────────
test_start "a_folder_is_inside_another_only_below_it"
with_lib plugins/doctor/libexec/backup.sh 'for pair in "/ /home" "/ /" "/a /a/b" "/a /a" "/a /ab" "/a/b /a"; do
  _backup_is_inside ${pair% *} ${pair#* } && echo "$pair"; done; true'
assert_equals "0|/ /home
/a /a/b" "$RC|$OUT" "not at it, beside it or above it"

test_start "a_backup_without_a_place_of_its_own_fails"
with_lib tests/framework/assertions.sh ': >file; rc=0; DOTFILES_BACKUP_DIR="$HOME/file/x" "$BASH" "$ROOT/plugins/doctor/libexec/backup.sh" 2>/dev/null || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$(tail -n 1 <<<"$OUT")" "where no folder can be made"
with_lib tests/framework/assertions.sh 'rc=0; DOTFILES_BACKUP_DIR="$HOME" "$BASH" "$ROOT/plugins/doctor/libexec/backup.sh" || rc=$?; echo "$rc"; ls -A'
assert_equals "0|1" "$RC|$(tail -n 1 <<<"$OUT")" "and where it would save itself; nothing is written"
assert_contains "$H is the folder to save: set DOTFILES_BACKUP_DIR to another" "$OUT" "and says what to do"

print_summary
