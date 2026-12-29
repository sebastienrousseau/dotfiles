#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016,SC2030,SC2031,SC2329
# proofs/Dotfiles/Whole.lean says which file is there after a run of `dot
# doctor backup` or `dot doctor snapshot new`, and what a backup holds. Here
# lib/dot/whole-file.sh and the two scripts do it, in folders of this test.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"
source "$REPO_ROOT/lib/dot/whole-file.sh"

# content FILE: old, late, new or none; a half is what no row may show.
content() { if [[ -e "$1" ]]; then cat "$1"; else echo none; fi; }

# parts FOLDER: whether an unfinished file is left there.
parts() { if compgen -G "$1/.*.part.*" >/dev/null; then echo yes; else echo no; fi; }

# ends HOW: what the work does, after it has printed half of it.
ends() {
  : >"$WORK/ran"
  [[ "$late" == none ]] || printf '%s\n' "$late" >"$WORK/w/file"
  case "$1" in
    killed) echo half && sh -c 'kill -9 "$PPID"' ;;
    fails) echo half && return 1 ;;
    writes) echo new ;;
  esac
}

write_row() {
  local rc=0 late="$3" ran=no words=()
  rm -rf "${WORK:?}/w" "$WORK/ran" && mkdir "$WORK/w"
  [[ "$2" == none ]] || printf '%s\n' "$2" >"$WORK/w/file"
  [[ "$1" == no ]] || words=(--replace)
  { dot_write_whole ${words[@]+"${words[@]}"} "$WORK/w/file" ends "$4" || rc=$?; } 2>/dev/null
  [[ "$rc" != 137 ]] || rc=killed
  [[ ! -e "$WORK/ran" ]] || ran=yes
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$(content "$WORK/w/file")" "$(parts "$WORK/w")" "$ran" "$rc"
}
test_start "a_file_is_written_whole_or_not_at_all"
proof_replay whole-write write_row

test_start "only_you_may_read_what_is_written_whole"
late=none
rm -rf "${WORK:?}/w" && (umask 022 && dot_write_whole "$WORK/w/file" ends writes)
assert_equals "-rw-------" "$(ls -l "$WORK/w/file" | cut -c1-10)" "whatever the umask is"

test_start "a_folder_is_never_written_over"
mkdir "$WORK/w/folder" && rc=0
dot_write_whole --replace "$WORK/w/folder" ends writes || rc=$?
assert_equals "1:" "$rc:$(ls -A "$WORK/w/folder")" "and nothing is put into it"

# script FILE ARGS...: one of the two scripts, with the stubs.
script() {
  env -i HOME="$WORK/files/home/u" PATH="$STUBS:$WORK/base" WORK="$WORK" XDG_STATE_HOME="$WORK/state" NO_COLOR=1 \
    TMPDIR="$WORK" ${COV_ENV[@]+"${COV_ENV[@]}"} ${SANDBOX_ENV[@]+"${SANDBOX_ENV[@]}"} \
    "$BASH" "$REPO_ROOT/scripts/$1" "${@:2}" </dev/null >"$WORK/out" 2>&1
}

# The time stands still, so that the name of a backup can be taken, and the
# work of either script ends as $WORK/ends says.
standing_time() {
  sandbox_stub date <<'EOF'
[ "$1" != -Iseconds ] || case "$(cat "$WORK/ends")" in
  fails) exit 1 ;;
  killed) kill -9 "$PPID" ;;
esac
echo then
EOF
  sandbox_stub tar <<'EOF'
[ "$1" != --version ] || { echo "tar (GNU tar)"; exit; }
case "$(cat "$WORK/ends")" in
  fails) echo half; exit 2 ;;
  killed) echo half; kill -9 "$PPID" ;;
  writes) echo new ;;
esac
EOF
}

command_row() {
  local file="$WORK/disk/dotfiles-backup-then.tgz" fails=no after
  rm -rf "${WORK:?}/disk" "${WORK:?}/state"
  [[ "$1" == backup ]] || file="$WORK/state/dot/config/snapshots/baseline.json"
  mkdir -p "$(dirname "$file")" "$WORK/files/home/u"
  [[ "$2" == none ]] || printf '%s\n' "$2" >"$file"
  printf '%s' "$3" >"$WORK/ends"
  SANDBOX_ENV=(DOTFILES_BACKUP_DIR="$WORK/disk")
  if [[ "$1" == backup ]]; then
    script security/backup.sh || fails=yes
  else
    script diagnostics/snapshot.sh --baseline || fails=yes
  fi
  after="$(content "$file")"
  # A whole snapshot ends with its last brace.
  [[ "$1:$after" != snapshot:"{"*'"timestamp": "then"'*$'\n}' ]] || after=new
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$after" "$fails"
}
test_start "a_backup_or_snapshot_cut_short_does_not_look_finished"
standing_time
proof_replay whole-command command_row

test_start "a_shell_with_a_strange_name_leaves_the_snapshot_readable"
rm -rf "${WORK:?}/state" && printf 'writes' >"$WORK/ends"
SANDBOX_ENV=('SHELL=/opt/a"b\c')
script diagnostics/snapshot.sh --baseline
assert_equals 'a"b\c' "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["shell"])' \
  "$WORK/state/dot/config/snapshots/baseline.json" 2>&1)" "it is JSON, with that name in it"

tar_row() {
  local kept=yes says="bsdtar 3"
  [[ "$1" != gnu ]] || says="tar (GNU tar) 1.35"
  sandbox_stub tar <<<"[ \"\$1\" != --version ] || { echo '$says'; exit; }
echo new; exit $2"
  rm -rf "${WORK:?}/disk"
  SANDBOX_ENV=(DOTFILES_BACKUP_DIR="$WORK/disk")
  script security/backup.sh || kept=no
  [[ "$kept:$(ls -A "$WORK/disk")" != no:?* ]] || kept="no, but a file is left"
  printf '%s\t%s\t%s\n' "$1" "$2" "$kept"
}
test_start "an_archive_is_kept_when_tar_wrote_all_of_it"
proof_replay whole-tar tar_row

# The files of the model, and this machine's own tar.
FILES="home/u/a;home/u/.cache/c;home/u/.cachet;home/u/.local/share/Trash/t;home/u/.backups/old;home/u/.backups2/x;home/u/w [1]*/b;home/u/w 1/b"
backup_row() {
  local file list="" archive files
  IFS=';' read -r -a files <<<"$FILES"
  rm -rf "${WORK:?}/files" "$WORK/taken" && mkdir -p "$WORK/files/disk" "$WORK/taken"
  for file in "${files[@]}"; do
    mkdir -p "$WORK/files/$(dirname "$file")" && echo x >"$WORK/files/$file"
  done
  SANDBOX_ENV=(DOTFILES_BACKUP_SRC="$WORK/files/$1" DOTFILES_BACKUP_DIR="$WORK/files/$2")
  script security/backup.sh
  archive="$(find "$WORK/files/$2" -maxdepth 1 -name 'dotfiles-backup-*.tgz')"
  [[ -z "$archive" ]] || tar -xzf "$archive" -C "$WORK/taken"
  for file in "${files[@]}"; do
    [[ ! -e "$WORK/taken/${WORK#/}/files/$file" ]] || list="$list;$file"
  done
  printf '%s\t%s\t%s\n' "$1" "$2" "${list#;}"
}
test_start "a_backup_holds_all_but_caches_and_backups"
sandbox_unstub tar date
proof_replay whole-backup backup_row

test_start "a_home_that_is_a_link_is_saved_with_what_is_in_it"
backup_row home/u disk >/dev/null
rm -f "$WORK/files/disk"/* && ln -s "$WORK/files/home/u" "$WORK/files/link"
SANDBOX_ENV=(HOME="$WORK/files/link" DOTFILES_BACKUP_DIR="$WORK/files/disk")
script security/backup.sh
assert_contains "files/home/u/a" "$(tar -tzf "$WORK/files/disk"/*.tgz)" "not the link alone"

print_summary
