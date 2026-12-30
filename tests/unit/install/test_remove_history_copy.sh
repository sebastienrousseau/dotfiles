#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# install/migrate/remove-history-copy.sh: the copy of the shell history that
# `dot shell history list` kept until 0.2.581 goes, and nothing else does:
# not a database of somebody's own, not a link, not a file that
# DOTFILES_HISTORY_DB names. The script runs by itself in a made-up home;
# chezmoi is never started.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

STEP="$REPO_ROOT/install/migrate/remove-history-copy.sh"
HOOK="$REPO_ROOT/defaults/run_after_34-remove-history-copy.sh.tmpl"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/history-copy.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
TYPED="made-up-command --token made-up"
N=0

# database FILE SQL...: make FILE with these statements.
database() {
  python3 - "$@" <<'PY'
import sqlite3
import sys

con = sqlite3.connect(sys.argv[1])
for statement in sys.argv[2:]:
    con.execute(statement)
con.commit()
con.close()
PY
}
OURS="CREATE TABLE IF NOT EXISTS history (ts INTEGER, cmd TEXT)"

# fresh: a new home; COPY is where the old versions kept their database.
fresh() {
  N=$((N + 1))
  H="$WORK/home $N"
  COPY="$H/.local/share/dotfiles/history.sqlite"
  mkdir -p "$H/.local/share/dotfiles"
}
ours() { database "$COPY" "$OURS" "INSERT INTO history VALUES (1, '$TYPED')"; }

# step [NAME=VALUE...]: run it; sets OUT and RC.
step() {
  RC=0
  OUT="$(cd "$H" && env -i "${TRACE_ENV[@]}" HOME="$H" PATH="${STEP_PATH:-$PATH}" "$@" "${BASH:-bash}" "$STEP" 2>&1)" || RC=$?
}

# stays WHAT [NAME=VALUE...]: the step says nothing and the file is untouched.
stays() {
  local what="$1" before
  shift
  before="$(cksum <"$COPY")"
  step "$@"
  assert_equals "0|" "$RC|$OUT" "$what: nothing to say"
  assert_equals "$before" "$(cksum <"$COPY" 2>/dev/null)" "$what: it stays"
}

test_start "our_copy_goes_and_that_is_said"
fresh
ours
echo keep >"$H/.local/share/dotfiles/other"
step
assert_equals "0" "$RC" "exits 0"
assert_file_not_exists "$COPY" "the copy is gone"
assert_equals "1" "$(grep -c . <<<"$OUT")" "one line is said"
assert_contains "$COPY" "$OUT" "and names the file"
assert_not_contains "made-up-command" "$OUT" "and nothing that was in it"
assert_equals "other" "$(ls -A "$H/.local/share/dotfiles")" "what lies beside it stays"
step
assert_equals "0|" "$RC|$OUT" "the next run has nothing to do"

test_start "an_empty_copy_goes_too"
fresh
database "$COPY" "$OURS"
step
assert_file_not_exists "$COPY" "our table without a row in it"

test_start "a_database_of_somebody_s_own_stays"
fresh
database "$COPY" "CREATE TABLE history (ts INTEGER, cmd TEXT, host TEXT)"
stays "a table of that name with other columns"
fresh
database "$COPY" "CREATE TABLE commands (ts INTEGER, cmd TEXT)"
stays "a table of another name"
fresh
ours
database "$COPY" "CREATE TABLE notes (words TEXT)"
stays "our table and one more"
fresh
ours
database "$COPY" "CREATE INDEX mine ON history (cmd)"
stays "our table with an index of theirs"
fresh
database "$COPY" "CREATE TABLE x (y)" "DROP TABLE x"
stays "a database without a table"

test_start "what_is_no_database_stays"
fresh
: >"$COPY"
stays "an empty file"
echo "$TYPED" >"$COPY"
stays "a text"
{ printf 'SQLite format 3\0' && echo broken; } >"$COPY"
stays "a broken database"

test_start "only_a_plain_file_goes"
fresh
ours
mv "$COPY" "$H/elsewhere.sqlite"
ln -s "$H/elsewhere.sqlite" "$COPY"
step
assert_equals "0|" "$RC|$OUT" "a link: nothing to say"
assert_true '[[ -L "$COPY" && -s "$H/elsewhere.sqlite" ]]' "the link stays, and so does what it leads to"
fresh
mkdir "$COPY"
step
assert_equals "0|" "$RC|$OUT" "a folder: nothing to say"
assert_dir_exists "$COPY" "and it stays"

test_start "a_file_the_setting_names_stays"
fresh
ours
stays "the same path" DOTFILES_HISTORY_DB="$COPY"
stays "the path in other words" DOTFILES_HISTORY_DB="$H/.local/./share/dotfiles/../dotfiles/history.sqlite"
stays "from the folder you are in" DOTFILES_HISTORY_DB=.local/share/dotfiles/history.sqlite
ln -s "$COPY" "$H/link.sqlite"
stays "through a link" DOTFILES_HISTORY_DB="$H/link.sqlite"
step DOTFILES_HISTORY_DB="$H/mine.sqlite"
assert_file_not_exists "$COPY" "a setting that names another file does not keep it"

test_start "only_the_old_path_is_looked_at"
fresh
ours
mkdir -p "$H/data/dotfiles"
cp "$COPY" "$H/data/dotfiles/history.sqlite"
step XDG_DATA_HOME="$H/data"
assert_file_exists "$H/data/dotfiles/history.sqlite" "XDG_DATA_HOME never was that path"
assert_file_not_exists "$COPY" "the old path is"

test_start "without_python_or_a_file_it_does_nothing"
fresh
step
assert_equals "0|" "$RC|$OUT" "no file"
ours
mkdir "$WORK/bare"
STEP_PATH="$WORK/bare" stays "no python3 to look with"

test_start "a_file_that_cannot_be_deleted_does_not_stop_the_apply"
if [[ "$(id -u)" -ne 0 ]]; then
  fresh
  ours
  chmod 500 "$H/.local/share/dotfiles"
  step
  chmod 700 "$H/.local/share/dotfiles"
  assert_equals "0" "$RC" "exits 0"
  assert_contains "delete $COPY yourself" "$OUT" "and says what to do"
fi

# An apply saves what it is about to change, then changes it, then runs this
# step. The first part here is the real dot_gen_record.
test_start "nothing_of_it_is_in_a_generation"
fresh
ours
echo old >"$H/.bashrc"
printf 'one\t.bashrc\n' >"$WORK/changes"
env -i HOME="$H" XDG_STATE_HOME="$H/.local/state" PATH="$PATH" "${BASH:-bash}" -c \
  'set -euo pipefail; source "$1"; dot_gen_record apply' _ "$REPO_ROOT/lib/dot/generations.sh" <"$WORK/changes" >"$WORK/recorded" 2>&1
assert_equals "0" "$?" "a generation is recorded"
saved="$(find "$H/.local/share/dotfiles/backups" -name .bashrc -type f)"
assert_equals "old" "$(cat "${saved:-/dev/null}")" "and holds the file that changes"
step
assert_equals "" "$(grep -rlF "made-up-command" "$H" 2>/dev/null)" "no file of the home holds the history any more"
assert_equals "" "$(find "$H" -name 'history.sqlite*')" "nor its name"

# The hook as chezmoi would write it out: its two template lines gone, and the
# path to the script filled in.
test_start "the_hook_runs_it_and_never_stops_the_apply"
sed -e '/^{{-/d' -e "s|^script=.*|script='$STEP'|" "$HOOK" >"$WORK/hook"
fresh
ours
env -i HOME="$H" PATH="$PATH" "${BASH:-bash}" "$WORK/hook" >"$WORK/said" 2>&1
assert_equals "0" "$?" "it succeeds"
assert_file_not_exists "$COPY" "and the copy is gone"
printf 'exit 7\n' >"$WORK/fails"
sed -i.bak "s|^script=.*|script='$WORK/fails'|" "$WORK/hook"
env -i HOME="$H" PATH="$PATH" "${BASH:-bash}" "$WORK/hook" >"$WORK/said" 2>&1
assert_equals "0" "$?" "a step that fails does not fail the apply"

print_summary
