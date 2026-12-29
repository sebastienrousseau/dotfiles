#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2317
# lib/dot/generations.sh itself, where its programs cannot be made to meet the
# failure: each one must be passed on, because a rollback that reports success
# after it is the one thing worse than none.
# tests/unit/ops/test_generations.sh runs the programs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-genlib.XXXXXX")"
trap 'chmod -R u+rwx "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
LIB="$REPO_ROOT/lib/dot/generations.sh"

# lib SCRIPT ARG...: run SCRIPT with the library loaded and $HOME a new, empty
# home with one generation, $GEN, that saved .rc as "old"; .rc is "new" now.
lib() {
  local script="$1"
  shift
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  RC=0
  OUT="$(HOME="$H" XDG_DATA_HOME="$H/data" XDG_RUNTIME_DIR="$H" XDG_STATE_HOME="$H/state" DOT_LOCK_WAIT=0 \
    bash -c 'source "$1"; script="$2"; shift 2
      echo old >"$HOME/.rc"
      GEN="$(dot_gen_record pre_apply <<<"one	.rc")" || exit 90
      echo new >"$HOME/.rc"
      ROOT="$(dot_gen_root)"
      eval "$script"' _ "$LIB" "$script" "$@" 2>&1)" || RC=$?
}
rc_file() { cat "$H/.rc"; }

test_start "a_saved_file_is_put_back"
lib 'dot_gen_diff "$GEN"; dot_gen_restore_file "$GEN" .rc'
assert_equals "0 old" "$RC $(rc_file)" "$OUT"
assert_contains "restore	.rc" "$OUT" "as the difference said it would"
lib 'dot_gen_rollback "$GEN"'
assert_equals "0 old" "$RC $(rc_file)" "by a rollback as well: $OUT"

test_start "a_damaged_generation_is_refused_by_each_way_back"
for call in 'dot_gen_diff "$GEN"' 'dot_gen_rollback "$GEN"' 'dot_gen_restore_file "$GEN" .rc'; do
  lib 'echo "file	644	0	.rc" >"$ROOT/$GEN/.backup_manifest"; '"$call"
  assert_equals "1 new" "$RC $(rc_file)" "$call"
  assert_contains "is damaged" "$OUT" "and it says why"
done
lib 'echo changed >"$ROOT/$GEN/.rc"; dot_gen_restore_file "$GEN" .rc'
assert_equals "1 new" "$RC $(rc_file)" "a changed copy"

test_start "a_file_it_did_not_save_cannot_be_restored"
lib 'dot_gen_restore_file "$GEN" .other'
assert_equals "1" "$RC" "$OUT"

test_start "no_rollback_without_a_copy_of_the_present"
lib 'dot_gen_record() { return 1; }; dot_gen_rollback "$GEN"'
assert_equals "1 new" "$RC $(rc_file)" "nothing was replaced"
assert_file_not_exists "$H/data/dotfiles/backups/.rollback" "and no rollback counts as begun"

test_start "a_file_stays_when_its_copy_cannot_be_made"
lib '_dot_gen_swap "$HOME/no-such-copy" "$HOME/.rc"'
assert_equals "1 new" "$RC $(rc_file)" "$OUT"

# Root removes the file whatever the directory's mode.
if [[ "$(id -u)" -ne 0 ]]; then
  test_start "a_file_in_the_way_of_a_directory_that_cannot_go_is_a_failure"
  lib 'mkdir "$HOME/d"; echo x >"$HOME/d/f"; chmod 500 "$HOME/d"
    mkdir() { :; }
    _dot_gen_put_back "$ROOT/$GEN" dir 755 - d/f'
  assert_not_equals "0" "$RC" "$OUT"
fi

test_start "an_interrupted_rollback_to_a_removed_generation_is_forgotten"
lib 'printf "%s\nsafety\n" "$GEN" >"$ROOT/.rollback"; echo "[$(dot_gen_pending) $(_dot_gen_pending_safety)]"
  printf "backup_gone\nsafety\n" >"$ROOT/.rollback"; echo "[$(dot_gen_pending)]"
  : >"$ROOT/.rollback"; echo "[$(dot_gen_pending)]"; echo "$GEN"'
assert_equals "[$(tail -n 1 <<<"$OUT") safety] [] [] " "$(sed '$d' <<<"$OUT" | tr '\n' ' ')" "one that is there is finished"

test_start "a_number_of_backups_that_is_none_means_ten"
for max in 2x x2 0 -1 ''; do
  lib 'for i in 1 2 3 4 5 6 7 8 9 10 11; do dot_gen_record pre_apply <<<"one	.rc" >/dev/null; done
    DOTFILES_MAX_BACKUPS="$1" dot_gen_prune >/dev/null; dot_gen_list | grep -c .' "$max"
  assert_equals "10" "$OUT" "DOTFILES_MAX_BACKUPS=$max"
done
lib 'for i in 1 2 3; do dot_gen_record pre_apply <<<"one	.rc" >/dev/null; done
  DOTFILES_MAX_BACKUPS=2 dot_gen_prune >/dev/null; dot_gen_list | grep -c .'
assert_equals "2" "$OUT" "and two means two"

# applies STATUS: an apply that changes .rc, as chezmoi's STATUS tells it, and
# a rollback. As with a status.pathStyle of the user's own, a path is whole
# unless it is asked for relative.
applies() {
  lib 'says() {
      local home="$HOME/"
      [[ " $* " != *" --path-style=relative "* ]] || home=""
      [[ "$1" != status ]] || printf "$STATUS" "$home"
    }
    _DOT_GEN_CHEZMOI=(says) STATUS="$1"
    dot_gen_record_apply pre_apply >"$HOME/name" || exit 3
    echo applied >"$HOME/.rc"
    dot_gen_rollback "$(cat "$HOME/name")"' "$1"
}
test_start "an_apply_is_saved_whatever_the_path_style"
applies ' M %s.rc\n'
assert_equals "0 new" "$RC $(rc_file)" "the rollback that says it is done is: $OUT"

test_start "no_apply_when_a_name_cannot_be_saved"
applies ' M %s.rc\n M two\nlines\n'
assert_equals "3 new" "$RC $(rc_file)" "a name with a line break"
assert_contains "the status has a line that is not understood: lines" "$OUT" "and it names the line"
for name in '\t.rc' '.rc\t'; do
  applies " M %s.rc\n M $name\n"
  assert_equals "3 new" "$RC $(rc_file)" "a tab at an end of the name: $name"
  assert_contains "cannot save a name" "$OUT" "and it says why"
done

# hook SETUP: the hook as chezmoi runs it, with a chezmoi that notes what it
# is asked.
hook() {
  lib 'printf "#!/bin/sh\nprintf \"%%s \" \"\$@\" >>\"%s\"\necho \" M .rc\"\n" "$HOME/asked" >"$HOME/chezmoi"
    chmod +x "${HOME:?}/chezmoi"
    export CHEZMOI_EXECUTABLE="$HOME/chezmoi" CHEZMOI_SOURCE_DIR=/src CHEZMOI_DEST_DIR="$HOME"
    '"$1"'; dot_gen_hook'
}
test_start "the_hook_asks_with_the_settings_of_the_running_apply"
hook 'export CHEZMOI_CONFIG_FILE="$HOME/config"; : >"$CHEZMOI_CONFIG_FILE"'
assert_equals "0" "$RC" "$OUT"
assert_contains "--config $H/config" "$(cat "$H/asked")" "its settings file"
hook 'export CHEZMOI_CONFIG_FILE="$HOME/none"'
assert_equals "0" "$RC" "$OUT"
assert_not_contains "--config" "$(cat "$H/asked")" "but none that is not there"

test_start "the_hook_stops_the_apply_when_another_is_writing"
hook 'dot_lock() { return 1; }'
assert_equals "1" "$RC" "$OUT"
assert_file_not_exists "$H/asked" "before anything is asked or saved"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
