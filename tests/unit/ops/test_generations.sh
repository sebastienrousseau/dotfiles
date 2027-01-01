#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2154
# lib/dot/generations.sh through the two programs that use it: what
# chezmoi-apply.sh saves, rollback.sh puts back exactly (content, mode,
# symlinks, created files gone), or refuses with nothing changed.
# test_generations_crash*.sh kill both half way.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

source "$SCRIPT_DIR/../../framework/generations_fixture.sh"

new_home
BEFORE="$(home_is)"

# ── The way back ────────────────────────────────────────────────────
test_start "a_rollback_gives_back_exactly_the_home_before_the_apply"
umask 022
run "$APPLY"
AFTER="$(home_is)"
assert_equals "0" "$RC" "the apply runs"
assert_not_equals "$BEFORE" "$AFTER" "and changes the home"
run "$ROLLBACK" --force
assert_equals "0" "$RC" "one command, no words"
assert_equals "$BEFORE" "$(home_is)" "content, modes, symlinks, deleted and created paths"
assert_contains "all verified" "$OUT" "says it checked"
assert_contains "Not undone: installed packages and tools, what run_ scripts" "$OUT" "and what it does not undo"
assert_contains "the next apply brings the same change back" "$OUT" "the source is still the new one"

test_start "a_rollback_asks_no_ai"
# It did, unasked, and Claude was paid for it.
new_home
run "$APPLY"
mkdir -p "$WORK/paid"
printf '#!/bin/sh\necho "$*" >>"%s/asked"\n' "$WORK/paid" >"$WORK/paid/dot"
chmod +x "${WORK:?}/paid/dot"
EXTRA=(DOTFILES_AI=1 PATH="$WORK/paid:$PATH")
run "$ROLLBACK" --force
EXTRA=()
assert_equals "0" "$RC" "it is done"
assert_file_not_exists "$WORK/paid/asked" "and dot ai is not started"
assert_contains "To ask an AI about it: dot ai ask" "$OUT" "it says how to ask"
run "$APPLY"
run "$ROLLBACK" --force
assert_not_contains "To ask an AI" "$OUT" "but not where the AI tools are off"

test_start "backups_are_private"
assert_equals "700" "$(mode_of "$B")" "the backup directory is 0700"
assert_equals "" "$(find "$B" -type d ! -perm 700)" "and every directory in it"
test_start "an_older_open_backup_directory_is_closed"
chmod 755 "$B"
run "$ROLLBACK" backup
assert_equals "700" "$(mode_of "$B")" "the next backup makes it 0700"

test_start "a_rollback_can_be_undone"
new_home
run "$APPLY"
run "$ROLLBACK" --force
n="$(sed -n 's/.*rollback-to \([0-9]*\)$/\1/p' <<<"$OUT")"
run "$ROLLBACK" rollback-to "$n" --force
assert_equals "0" "$RC" "with the command it named (rollback-to $n)"
assert_equals "$AFTER" "$(home_is)" "the home is as the apply left it"
run "$ROLLBACK" --force
assert_equals "$BEFORE" "$(home_is)" "and the apply can be rolled back again"

test_start "each_rollback_goes_one_apply_further_back"
new_home
printf ' M .bashrc\n' >"$WORK/status"
printf 'echo "$(cat "$HOME/.bashrc")+" >"$HOME/.bashrc"\n' >"$WORK/change2.sh"
mv "$WORK/change.sh" "$WORK/change1.sh"
mv "$WORK/change2.sh" "$WORK/change.sh"
for _ in 1 2 3; do run "$APPLY"; done
assert_equals "mine+++" "$(cat "$H/.bashrc")" "three applies"
for want in mine++ mine+ mine; do
  run "$ROLLBACK" --force
  assert_equals "$want" "$(cat "$H/.bashrc")" "back to $want"
done
run "$ROLLBACK" --force
assert_equals "1" "$RC" "then there is nothing further back"
assert_equals "mine" "$(cat "$H/.bashrc")" "and nothing changes"

test_start "pruning_keeps_the_newest_and_never_the_one_in_use"
EXTRA=(DOTFILES_MAX_BACKUPS=2)
new_home
for _ in 1 2 3; do run "$APPLY"; done
assert_equals "2" "$(count)" "two are kept"
run "$ROLLBACK" rollback-to 2 --force
assert_equals "0" "$RC" "going back to the oldest works though its safety copy makes three"
assert_equals "mine+" "$(cat "$H/.bashrc")" "restored"
assert_equals "2" "$(count)" "and two are kept after it"
EXTRA=()
mv "$WORK/change1.sh" "$WORK/change.sh"
printf '%s\n' "$STATUS" >"$WORK/status"

test_start "files_of_your_own_in_a_created_directory_stay"
new_home
run "$APPLY"
echo own >"$H/.config/tool/own"
run "$ROLLBACK" --force
assert_equals "0" "$RC" "the rollback succeeds"
assert_equals "own" "$(cat "$H/.config/tool/own")" "your file is there"
assert_file_not_exists "$H/.config/tool/a" "the created file is gone"
assert_contains "Kept $H/.config/tool" "$OUT" "and the directory is named"

test_start "a_directory_in_the_way_is_saved_first"
new_home
run "$APPLY"
rm -f "$H/.bashrc"
mkdir -p "$H/.bashrc/sub"
echo inner >"$H/.bashrc/sub/f"
run "$ROLLBACK" --force
assert_equals "$BEFORE" "$(home_is)" "the file is back"
assert_equals "inner" "$(cat "$(generations _pre_rollback)/.bashrc/sub/f")" "what the directory held is in the safety copy"

# ── Refusals ────────────────────────────────────────────────────────
test_start "a_damaged_generation_is_refused_before_anything_changes"
for damage in 'echo x >>"$G/.private"' 'rm "$G/.bashrc"' 'echo x >>"$G/.backup_manifest"' 'rm "$G/.backup_manifest"'; do
  new_home
  run "$APPLY"
  G="$(generations _pre_apply)"
  eval "$damage"
  run "$ROLLBACK" --force
  assert_equals "1" "$RC" "exit 1 after: $damage"
  assert_contains "is damaged" "$OUT" "says why"
  assert_equals "$AFTER" "$(home_is)" "nothing changed"
done

test_start "no_apply_without_a_generation"
new_home
run "$APPLY" # makes the directory
rm -f "$WORK/applied"
rm -rf "$B"
: >"$B" # a file: no directory can be made there
run "$APPLY"
assert_not_equals "0" "$RC" "the apply fails"
assert_file_not_exists "$WORK/applied" "chezmoi apply never ran"
assert_contains "nothing was applied" "$OUT" "and it says so"
EXTRA=(DOTFILES_BACKUP_ON_APPLY=0)
run "$APPLY"
assert_equals "0" "$RC" "DOTFILES_BACKUP_ON_APPLY=0 applies anyway"
assert_file_exists "$WORK/applied" "chezmoi apply ran"

test_start "no_apply_without_checksums"
# A generation without them could not be checked when it is put back.
mkdir -p "$WORK/nosum"
for tool in sha256sum shasum; do printf '#!/bin/sh\nexit 1\n' >"$WORK/nosum/$tool"; done
chmod +x "${WORK:?}/nosum/sha256sum" "${WORK:?}/nosum/shasum"
new_home
EXTRA=(PATH="$WORK/nosum:$WORK/stubs:$SYS")
run "$APPLY"
assert_not_equals "0" "$RC" "the apply fails"
assert_file_not_exists "$WORK/applied" "chezmoi apply never ran"
assert_equals "0" "$(count)" "and no half-made generation is left"
cp "$WORK/status" "$WORK/status.all"
printf ' A .new\n' >"$WORK/status" # nothing to save, only a path to remove
run "$APPLY"
assert_not_equals "0" "$RC" "nor does one that only creates files"
assert_file_not_exists "$WORK/applied" "chezmoi apply never ran"
mv "$WORK/status.all" "$WORK/status"

test_start "a_dry_run_with_nothing_to_change_succeeds"
EXTRA=()
new_home
run "$APPLY"
run "$ROLLBACK" --force
run "$ROLLBACK" rollback-to 2 --dry-run
assert_equals "0" "$RC" "the home already is as it was before the apply"
assert_contains "Nothing to change" "$OUT" "and it says so"

test_start "no_apply_when_a_name_cannot_be_saved"
EXTRA=()
new_home
printf 'x' >"$H/.config/old/deep/two
lines"
run "$APPLY"
assert_not_equals "0" "$RC" "a line break in a name has no place in the list of what was saved"
assert_contains "cannot save a name with a line break" "$OUT" "which is said"
assert_file_not_exists "$WORK/applied" "and chezmoi apply never ran"
assert_equals "0" "$(count)" "and no generation that lacks the file is left"

# A backup's own notes are read back later: a sequence that is no number
# counts as none, and is never worked out, which could run a command.
test_start "a_sequence_that_is_no_number_is_not_worked_out"
new_home
run "$APPLY"
root="$(dirname "$(find "$H" -name .backup_meta | head -n 1)")/.."
for entry in "20200101_000001 -5" "20200101_000000 0" "20190101_000000 x[\$(touch \$HOME/ran)]9"; do
  mkdir "$root/backup_${entry%% *}"
  printf 'seq=%s\n' "${entry#* }" >"$root/backup_${entry%% *}/.backup_meta"
done
listed="$(HOME="$H" bash -c 'source "$1"; dot_gen_list' _ "$REPO_ROOT/lib/dot/generations.sh" 2>&1 | tail -n 3 | tr '\n' ' ')"
assert_equals "backup_20200101_000001 backup_20200101_000000 backup_20190101_000000 " "$listed" "they come last, by the time in their names"
printf ' M .bashrc\n' >"$WORK/status"
run "$APPLY"
printf '%s\n' "$STATUS" >"$WORK/status"
assert_equals "0" "$RC" "the next apply is saved: $OUT"
assert_file_not_exists "$H/ran" "and nothing in the notes was run"

test_start "no_apply_when_chezmoi_cannot_say_what_changes"
EXTRA=(STUB_STATUS_RC=1)
new_home
run "$APPLY"
assert_not_equals "0" "$RC" "the apply fails"
assert_file_not_exists "$WORK/applied" "chezmoi apply never ran"
run "$APPLY" --keep-going
assert_file_exists "$WORK/applied" "an apply that goes on after errors is let through"
assert_equals "1" "$(count _pre_apply)" "with what is known saved"
EXTRA=()

test_start "a_path_that_cannot_be_put_back_is_named_and_tried_again"
if [[ "$(id -u)" == 0 ]]; then
  test_skip "running as root, or no PID 1 to see"
else
  new_home
  run "$APPLY"
  chmod 555 "$H/.config"
  run "$ROLLBACK" --force
  assert_equals "1" "$RC" "exit 1"
  assert_contains "not restored: $H/.config/old/one" "$OUT" "the path is named"
  rm -f "$WORK/applied"
  run "$APPLY"
  assert_file_not_exists "$WORK/applied" "no apply on top of half a rollback"
  assert_contains "finish it first: dot doctor rollback" "$OUT" "which says what to do"
  run "$ROLLBACK" status
  assert_contains "was interrupted; finish it: dot doctor rollback" "$OUT" "status says it too"
  chmod 755 "$H/.config"
  run "$ROLLBACK" --force
  assert_equals "0" "$RC" "the same command finishes it"
  assert_equals "$BEFORE" "$(home_is)" "and the home is the old one"
fi

# ── Backups from before generations ─────────────────────────────────
test_start "a_backup_without_a_manifest_is_still_restored"
new_home
mkdir -p "$B/backup_20260101_000000_pre_apply/.config/app"
echo older >"$B/backup_20260101_000000_pre_apply/.bashrc"
echo older >"$B/backup_20260101_000000_pre_apply/.config/app/conf"
ln -s old-target "$B/backup_20260101_000000_pre_apply/.vimrc"
printf 'timestamp=20260101_000000\nreason=pre_apply\n' >"$B/backup_20260101_000000_pre_apply/.backup_meta"
run "$ROLLBACK" --force
assert_equals "0" "$RC" "exit 0"
assert_equals "older older" "$(cat "$H/.bashrc" "$H/.config/app/conf" | tr '\n' ' ' | sed 's/ $//')" "its files are back"
assert_equals "old-target" "$(readlink "$H/.vimrc")" "a symlink as a symlink"
assert_equals "v" "$(cat "$H/elsewhere/vimrc")" "not written through the one that was there"
assert_file_not_exists "$H/.backup_meta" "its metadata stays out of the home"
assert_contains "has no manifest: files the apply created are not known" "$OUT" "and the limit is stated"

# refused WHY TEXT: neither a rollback, a preview nor one file, and no change.
refused() {
  local args
  for args in "--force" "--dry-run" "restore .bashrc"; do
    # shellcheck disable=SC2086 # two words
    run "$ROLLBACK" $args
    assert_equals "1" "$RC" "$args: $1"
    assert_contains "$2" "$OUT" "$args: and says so"
  done
  assert_equals "$BEFORE" "$(home_is)" "the home is untouched"
}
test_start "half_of_a_backup_without_a_manifest_is_not_restored"
new_home
old="$B/backup_20260101_000000_pre_apply"
mkdir -p "$old"
echo older >"$old/.bashrc"
echo older >"$old/.private"
printf 'timestamp=20260101_000000\nreason=pre_apply\n' >"$old/.backup_meta"
printf '#!%s\nprintf "%%s\\0" "$1/.bashrc"\nexit 1\n' "$REAL_BASH" >"$WORK/stubs/find"
chmod +x "$WORK/stubs/find"
refused "a list that breaks off" "cannot be read in full"
rm -f "$WORK/stubs/find"
chmod 000 "$old/.private"
if [[ ! -r "$old/.private" ]]; then # root reads it all the same
  refused "a saved file that cannot be read" "cannot be read in full"
fi
chmod 600 "$old/.private"
run "$ROLLBACK" --force
assert_equals "0 older" "$RC $(cat "$H/.private")" "once all of it can be read, it is restored"

# ── Two steps on their own ──────────────────────────────────────────
# lib CMD...: CMD with the library loaded and one step replaced.
lib() {
  RC=0
  OUT="$(HOME="$H" XDG_DATA_HOME="$H/.local/share" "$REAL_BASH" -c 'set -uo pipefail
    source "$0/lib/dot/generations.sh"; eval "$1"; shift; "$@"' "$REPO_ROOT" "$@" 2>&1)" || RC=$?
}
test_start "no_checksum_is_a_failure_for_a_file_and_a_symlink"
new_home
for path in .bashrc .vimrc; do
  lib : _dot_gen_sum "$H/$path"
  assert_equals "0 64" "$RC ${#OUT}" "$path has one"
  lib '_dot_gen_sha256() { return 1; }' _dot_gen_sum "$H/$path"
  assert_equals "1" "$RC" "$path without a working tool"
done

test_start "a_file_that_could_not_be_put_back_is_a_failure"
run "$ROLLBACK" backup
name="$(basename "$(generations)")"
lib : dot_gen_restore_file "$name" .bashrc
assert_equals "0" "$RC" "it can be put back: $OUT"
lib '_dot_gen_swap() { return 1; }' dot_gen_restore_file "$name" .bashrc
assert_equals "1" "$RC" "a failed swap counts, though the file there looks right"

print_summary
