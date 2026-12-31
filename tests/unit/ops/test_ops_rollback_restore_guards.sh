#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# `dot doctor rollback restore` and `rollback-to` take user input that ends up in
# file paths and a sed script. Each guard is pinned by the exact outcome it
# prevents: an exit status, the refusal message, and no file written
# outside the sandbox. Found by mutation testing (R1, R4, R5): the guards
# were correct or broken without any test noticing.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

ROLLBACK="$REPO_ROOT/plugins/doctor/libexec/rollback.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/rb-guards.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

H="$WORK/home"
BK="$H/.local/share/dotfiles/backups/backup_20260101_000000"
mkdir -p "$BK/evil" "$H" "$WORK/run" "$WORK/stubs" "$WORK/outside" "$WORK/secret" "$WORK/home-sibling"
printf '#!/bin/sh\nexit 0\n' >"$WORK/stubs/chezmoi"
chmod +x "$WORK/stubs/chezmoi"
printf 'from-backup\n' >"$BK/.bashrc"
printf 'payload\n' >"$BK/evil/x"
printf 'secret\n' >"$WORK/secret/file"
: >"$BK/.backup_meta"

rb() {
  HOME="$H" XDG_DATA_HOME="$H/.local/share" XDG_STATE_HOME="$H/.local/state" \
    XDG_RUNTIME_DIR="$WORK/run" PATH="$WORK/stubs:$PATH" \
    bash "$ROLLBACK" "$@" </dev/null >"$WORK/out" 2>&1
}

test_start "backup_refuses_a_reason_that_is_no_name"
# It becomes part of the backup's directory name.
rb backup ../escape
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "Invalid backup reason: ../escape" "the reason is named"
assert_equals "backup_20260101_000000" "$(ls "$H/.local/share/dotfiles/backups")" "and nothing is saved"

test_start "backup_names_what_it_saves_when_asked"
touch "$H/.vimrc"
rb backup
assert_not_contains "Backing up:" "$(cat "$WORK/out")" "not by default"
rb backup --verbose
assert_file_contains "$WORK/out" "Backing up: .vimrc" "with --verbose"
rm -rf "${H:?}/.vimrc" "${H:?}"/.local/share/dotfiles/backups/backup_*_manual*

test_start "backup_that_cannot_be_saved_is_a_failure"
printf '#!/bin/sh\necho "No space left on device" >&2\nexit 1\n' >"$WORK/stubs/cp"
chmod +x "$WORK/stubs/cp"
touch "$H/.vimrc"
rb backup
assert_equals "1" "$?" "exit 1"
assert_not_contains "Backup created" "$(cat "$WORK/out")" "it is not said to be there"
rm "$H/.vimrc" "$WORK/stubs/cp"

test_start "restore_rejects_dotdot_before_resolving"
rb restore ../outside/x
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "Path traversal detected in file path" "the .. guard itself refuses"

test_start "restore_rejects_destination_symlinked_out_of_home"
ln -s "$WORK/outside" "$H/evil"
rb restore evil/x
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "destination escapes HOME directory" "refusal names the destination"
assert_file_not_exists "$WORK/outside/x" "nothing written through the symlink"
rm "$H/evil"

test_start "restore_rejects_destination_in_a_home_prefixed_sibling"
# $HOME=/w/home must not accept /w/home-sibling just because it shares
# the prefix.
ln -s "$WORK/home-sibling" "$H/evil"
rb restore evil/x
assert_equals "1" "$?" "exit 1"
assert_file_not_exists "$WORK/home-sibling/x" "nothing written to the sibling"
rm "$H/evil"

test_start "restore_makes_no_home_that_is_missing"
XDG_DATA_HOME="$H/.local/share" XDG_STATE_HOME="$H/.local/state" XDG_RUNTIME_DIR="$WORK/run" \
  HOME="$WORK/gone" bash "$ROLLBACK" restore evil/x </dev/null >"$WORK/out" 2>&1
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "destination escapes HOME directory" "a home that is not there holds nothing"
assert_false "[[ -e '$WORK/gone' ]]" "and is not made"

if [[ "$(id -u)" != 0 ]]; then # root can enter any directory
  test_start "restore_rejects_a_destination_it_cannot_enter"
  mkdir "$H/evil" && chmod 000 "${H:?}/evil"
  rb restore evil/x
  assert_equals "1" "$?" "exit 1"
  assert_file_contains "$WORK/out" "destination escapes HOME directory" "a directory that cannot be resolved counts as outside"
  chmod 755 "${H:?}/evil" && rmdir "$H/evil"
fi

test_start "restore_rejects_source_symlinked_out_of_the_backup"
ln -s "$WORK/secret" "$BK/sneaky"
rb restore sneaky/file
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "resolved path escapes backup directory" "refusal names the source"
assert_file_not_exists "$H/sneaky/file" "the outside file was not copied into HOME"
rm "$BK/sneaky"

test_start "restore_happy_path_still_works"
printf 'current\n' >"$H/.bashrc"
rb restore .bashrc
assert_equals "0" "$?" "exit 0"
assert_equals "from-backup" "$(cat "$H/.bashrc")" "backup content restored"
assert_equals "current" "$(cat "$H"/.bashrc.rollback.*)" "previous content kept aside"

test_start "restore_refuses_a_damaged_backup"
# A manifest nobody recorded a checksum for is one that was tampered with.
printf 'current\n' >"$H/.bashrc"
printf 'file\t644\t0\t.bashrc\n' >"$BK/.backup_manifest"
rb restore .bashrc
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "is damaged" "the refusal says the backup is damaged"
assert_equals "current" "$(cat "$H/.bashrc")" "the file is left as it is"
for option in "" --dry-run --force "--force --verbose"; do
  # shellcheck disable=SC2086 # none, one or two options
  rb rollback-to 1 $option
  assert_equals "1" "$?" "rollback-to 1 $option: exit 1"
  assert_file_contains "$WORK/out" "is damaged" "rollback-to 1 $option: for the same reason"
  assert_not_contains "No answer" "$(cat "$WORK/out")" "rollback-to 1 $option: without asking first"
done
assert_equals "current" "$(cat "$H/.bashrc")" "and nothing is rolled back"
rm "$BK/.backup_manifest"

test_start "restore_into_a_missing_directory"
rm -rf "$H/evil"
rb restore evil/x
assert_equals "0" "$?" "a deleted parent directory is recreated inside HOME"
assert_equals "payload" "$(cat "$H/evil/x")" "file restored"

test_start "rollback_to_rejects_a_non_numeric_index"
# Unanchored, "1w FILE" would reach `sed -n "${index}p"` as a write command.
rb rollback-to "1w $WORK/pwned"
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "Please specify a backup number" "rejected by the input check"
assert_file_not_exists "$WORK/pwnedp" "sed never ran the injected command"

test_start "rollback_to_rejects_a_suffixed_index"
rb rollback-to 1x
assert_equals "1" "$?" "exit 1"
assert_file_contains "$WORK/out" "Please specify a backup number" "rejected by the input check, not by lookup"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
