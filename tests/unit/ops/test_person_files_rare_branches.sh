#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# What dot does with a person's files when something rare is in the way: a
# socket in the home, a disk without hard links, a folder that cannot be
# moved, a copy that fails. Each case says what must still be there.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── saving before an apply ───────────────────────────────────────────────────
test_start "a_pipe_in_the_home_does_not_stop_a_save"
with_lib lib/dot/generations.sh 'echo text >file; mkfifo pipe
  name="$(printf "one\tpipe\none\tfile\n" | dot_gen_record pre_apply)"
  cut -f 1,4 "$(dot_gen_root)/$name/.backup_manifest"'
assert_equals "0|file	file" "$RC|$OUT" "the file is saved, and the pipe left out"

test_start "an_apply_to_another_home_saves_nothing_here"
with_lib lib/dot/generations.sh 'mkdir other; export CHEZMOI_DEST_DIR="$HOME/other"; dot_gen_hook; ls "$(dot_gen_root)" 2>/dev/null || true'
assert_equals "0|dot: nothing saved for a rollback: this apply writes to $H/other, not $H" "$RC|$OUT" "and says so"

test_start "an_apply_stops_when_the_save_fails"
with_lib lib/dot/generations.sh 'dot_gen_record_apply() { return 1; }
  export CHEZMOI_DEST_DIR="$HOME" CHEZMOI_EXECUTABLE=false CHEZMOI_SOURCE_DIR=/src; dot_gen_hook'
assert_equals "1" "$RC" "it fails, so chezmoi stops"
assert_contains "apply stopped before changing anything" "$OUT" "and says that nothing changed"

test_start "a_changed_file_is_one_path_and_a_folder_that_goes_a_tree"
with_lib lib/dot/generations.sh '_DOT_GEN_CHEZMOI=(chezmoi_says); chezmoi_says() { echo stays; }
  echo x >file; mkdir stays goes; ln -s goes link
  printf " M %s\n" file stays goes link | _dot_gen_from_status'
assert_equals "0|one	file
one	stays
tree	goes
one	link" "$RC|$OUT" "a link to a folder is a file here"

test_start "a_status_without_an_answer_says_what_was_the_reason"
status='_DOT_GEN_CHEZMOI=(chezmoi_says); rc=0; dot_external_failed() { [[ "$1" == *download* ]]; }
  chezmoi_says() { echo "chezmoi: $why" >&2; return 1; }; '
with_lib lib/dot/generations.sh "$status"'why="no such file"; _dot_gen_status || rc=$?; echo "$rc"'
assert_equals "0|chezmoi: no such file
1" "$RC|$OUT" "chezmoi's own words"
with_lib lib/dot/generations.sh "$status"'why="a download failed"; _dot_gen_status || rc=$?; echo "$rc"'
assert_equals "0|chezmoi: a download failed
2" "$RC|$OUT" "a download has a status of its own"
with_lib lib/dot/generations.sh "$status"'why="a download failed"; _dot_gen_status --keep-going || rc=$?; echo "$rc"'
assert_equals "0|0" "$RC|$OUT" "and none counts when the apply goes on"

# ── a whole file or none ─────────────────────────────────────────────────────
test_start "a_disk_without_hard_links_still_gets_whole_files"
with_lib lib/dot/whole-file.sh 'ln() { return 1; }; dot_write_whole new echo text; ls -A; cat new'
assert_equals "0|new
text" "$RC|$OUT" "the file is there, and no part of it beside it"

test_start "a_file_that_came_in_between_is_kept"
with_lib lib/dot/whole-file.sh 'ln() { echo theirs >new; return 1; }; rc=0; dot_write_whole new echo ours || rc=$?; echo "$rc $(cat new)"; ls -A'
assert_equals "0|2 theirs
new" "$RC|$OUT" "it says that something was there"

test_start "a_folder_that_takes_no_file_is_a_failure"
with_lib lib/dot/whole-file.sh 'mktemp() { return 1; }; rc=0; dot_write_whole new touch ran || rc=$?; echo "$rc"; ls -A'
assert_equals "0|1" "$RC|$OUT" "it is said, and nothing was run"
with_lib lib/dot/whole-file.sh ': >file; rc=0; dot_write_whole file/new touch ran 2>/dev/null || rc=$?; echo "$rc"; ls -A'
assert_equals "0|1
file" "$RC|$OUT" "and so is a folder that cannot be made"

# ── a log at its size ────────────────────────────────────────────────────────
test_start "a_log_of_exactly_the_limit_is_cut"
with_lib lib/dot/sdk.sh 'mkdir -p Library/Logs .local/share; printf "0123456789abcde\n%.0s" {1..65536} >Library/Logs/dot-theme-auto.log
  cp Library/Logs/dot-theme-auto.log Library/Logs/ollama.launchd.log; cp Library/Logs/dot-theme-auto.log .local/share/dotfiles.log
  truncate_one() { head -c 1048575 "$1" >part; cat part >"$1"; rm -f part; }; truncate_one Library/Logs/ollama.launchd.log
  "$BASH" "$ROOT/plugins/system/libexec/log-rotate.sh" >/dev/null; wc -c <Library/Logs/dot-theme-auto.log; wc -c <Library/Logs/ollama.launchd.log; ls .local/share'
assert_equals "0|262128
1048575
dotfiles.log
dotfiles.log.1.gz" "$RC|$(tr -d ' ' <<<"$OUT")" "its last quarter stays; one a byte smaller is left"

test_start "a_log_without_room_for_its_rest_is_left"
with_functions plugins/system/libexec/log-rotate.sh trim_job_logs 'MAX_SIZE_BYTES=4; mkdir -p Library/Logs; echo "many words" >Library/Logs/ollama.launchd.log
  mktemp() { return 1; }; rc=0; trim_job_logs || rc=$?; echo "$rc"; cat Library/Logs/ollama.launchd.log'
assert_equals "0|1
many words" "$RC|$OUT" "and that is said"

# ── a theme that is taken back ───────────────────────────────────────────────
records='THEME_TXN_OPERATION_DIR=.; : >chezmoi-records.tsv
  _theme_txn_chezmoi_record_changes() { printf "\t\t\nset\t/h/a\t{\"mode\":1}\ndelete\t/h/b\t\n"; }'
test_start "a_theme_rollback_restores_what_chezmoi_noted"
with_lib plugins/theme/libexec/sync/transaction.sh "$records"'
  chezmoi() { printf "%s\n" "$*"; }; _theme_txn_restore_chezmoi_records'
assert_equals '0|state set --bucket=entryState --key=/h/a --value={"mode":1}
state delete --bucket=entryState --key=/h/b' "$RC|$OUT" "one note is put back and one goes"

test_start "a_theme_rollback_says_which_notes_stay_wrong"
with_lib plugins/theme/libexec/sync/transaction.sh "$records"'
  chezmoi() { return 1; }
  _theme_txn_restore_files() { :; }; _theme_txn_release_lock() { :; }; _theme_txn_prune() { :; }
  _theme_txn_write_journal() { printf "%s: %s\n" "$@"; }
  THEME_TXN_ACTIVE=1; _theme_txn_rollback "renderer failed"'
assert_contains "chezmoi still records the failed apply for /h/a" "$OUT" "the first"
assert_contains "chezmoi still records the failed apply for /h/b" "$OUT" "the second"
assert_contains "rolled_back: renderer failed; chezmoi records not restored, run chezmoi apply to review" "$OUT" "and the journal has it"

# ── a module that replaces files ─────────────────────────────────────────────
test_start "a_module_waits_when_a_file_cannot_be_saved"
with_lib lib/dot/sdk.sh 'source "$ROOT/plugins/cli/libexec/registry/registry-change.sh"
  _registry_state_dir() { echo "$HOME/state"; }; _registry_clean_stream() { cat; }
  _registry_change_edited() { echo .rc; }
  echo mine >.rc; cp() { return 1; }; _registry_install_save root mod'
assert_equals "1" "$RC" "it fails before the install"
assert_contains "could not save $H/.rc; nothing was replaced" "$OUT" "and names the file"
assert_equals "mine" "$(cat "$H/.rc")" "which is as it was"

# ── a new source in the place of the old ─────────────────────────────────────
test_start "init_stops_when_the_old_source_cannot_move"
with_lib plugins/config/libexec/init.sh 'mkdir src; echo mine >src/f; mv() { return 1; }
  chezmoi() { echo "chezmoi ran"; }; _init_run url "$HOME/src" 1'
assert_equals "1" "$RC" "it fails"
assert_contains "could not move $H/src aside; nothing changed" "$OUT" "and says why"
assert_not_contains "chezmoi ran" "$OUT" "without a clone"
assert_equals "mine" "$(cat "$H/src/f")" "the old source is whole"

test_start "init_keeps_every_old_source"
with_lib plugins/config/libexec/init.sh 'date() { echo now; }
  for n in 1 2 3; do mkdir src; echo "$n" >src/f; _init_aside "$HOME/src"; done; cat src.bak.now/f src.bak.now_1/f src.bak.now_2/f'
assert_equals "0|$H/src.bak.now
$H/src.bak.now_1
$H/src.bak.now_2
1
2
3" "$RC|$OUT" "under a name of its own, also within one second"

# ── uninstall ────────────────────────────────────────────────────────────────
test_start "a_folder_that_fills_while_it_goes_is_removed_at_the_second_try"
with_lib scripts/uninstall.sh 'mkdir -p tree/sub; tries=0; sleep() { :; }
  rm() { tries=$((tries + 1)); ((tries > 1)) && command rm "$@"; }
  remove_tree tree; echo "$tries tries"; ls -A'
assert_equals "0|2 tries" "$RC|$OUT" "it is gone, after two tries"

test_start "a_copy_that_cannot_ask_removes_nothing"
mkdir -p "$WORK/lone"
trace_copy "$REPO_ROOT/scripts/uninstall.sh" "$WORK/lone/uninstall.sh"
trace_as uninstall.sh "$REPO_ROOT/scripts/uninstall.sh" # as a shell in its folder names it
RC=0
OUT="$(cd "$WORK/lone" && HOME="$WORK/lone" NO_COLOR=1 "$BASH" -c 'source "$HOME/uninstall.sh"; agreed; echo went on' 2>&1)" || RC=$?
assert_equals "1|[WARN] Nothing was removed: this copy cannot ask. To go ahead without being asked, add --force" "$RC|$OUT" "it ends there"
OUT="$(cd "$WORK/lone" && HOME="$WORK/lone" "$BASH" -c 'cd "$1"; . uninstall.sh; echo "$_UNINSTALL_ROOT"; agreed --force && echo told' _ "$WORK/lone" 2>&1)"
assert_equals "..
told" "$OUT" "and with --force it need not ask"

test_start "a_command_without_a_known_content_is_not_as_applied"
with_lib scripts/uninstall.sh 'echo mine >dot; chezmoi() { echo "{\"type\":\"file\"}"; }; rc=0; is_as_applied "$HOME/dot" || rc=$?; echo "$rc"
  chezmoi() { return 1; }; rc=0; is_as_applied "$HOME/dot" || rc=$?; echo "$rc"
  chezmoi() { echo "{\"contentsSHA256\":\"$(sha256_of dot)\"}"; }; rc=0; is_as_applied "$HOME/dot" || rc=$?; echo "$rc"'
assert_equals "0|1
1
0" "$RC|$OUT" "so it stays; one whose content chezmoi knows is"

test_start "an_uninstall_names_the_helpers_that_are_still_there"
with_lib scripts/uninstall.sh 'agreed() { :; }; uninstall_everything() { :; }; mkdir -p .local/bin; : >.local/bin/dot-ui; uninstall_main | grep -o "rm ~.*"'
assert_equals "0|rm ~/.local/bin/dot-ui" "$RC|$OUT" "and no others"

test_start "a_checkout_is_found_from_its_git_folder"
with_lib scripts/uninstall.sh 'mkdir -p tree/.git; files_of "$HOME/tree/.git"'
assert_equals "0|$(cd "$H/tree" && pwd -P)" "$RC|$OUT" "the folder it is in"

# ── export, import and backup ────────────────────────────────────────────────
test_start "a_backup_of_a_folder_that_is_gone_fails"
H="$WORK/gone"
RC=0
OUT="$(HOME="$WORK" DOTFILES_BACKUP_SRC="$H" DOTFILES_BACKUP_DIR="$WORK/kept" NO_COLOR=1 "$BASH" "$REPO_ROOT/plugins/doctor/libexec/backup.sh" 2>&1)" || RC=$?
assert_equals "1" "$RC" "it fails"
assert_contains "no folder $H" "$OUT" "and names the folder"
assert_false "[[ -e '$WORK/kept' ]]" "and makes no archive"

test_start "a_backup_without_a_home_names_no_folder_to_leave_out"
with_functions plugins/doctor/libexec/backup.sh _backup_left_out 'HOME="$HOME/gone"; rc=0; _backup_left_out /a /b 2>/dev/null || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails"

test_start "import_refuses_an_option_it_does_not_know"
RC=0
OUT="$(HOME="$WORK" "$BASH" "$REPO_ROOT/scripts/ops/bundle-restore.sh" --yess file 2>&1)" || RC=$?
assert_equals "64" "$RC" "a usage error"
assert_contains "unknown option '--yess'" "$OUT" "which names it"

# ── heal ─────────────────────────────────────────────────────────────────────
test_start "a_link_that_works_again_is_kept"
with_lib lib/dot/sdk.sh 'FIXES_APPLIED=0; source "$ROOT/plugins/doctor/libexec/heal-system.sh"
  touch there; ln -s there link; _remove_broken_link "$HOME/link" there; ls link'
assert_equals "0" "$RC" "$OUT"
assert_contains "works again; kept" "$OUT" "it says so"

print_summary
