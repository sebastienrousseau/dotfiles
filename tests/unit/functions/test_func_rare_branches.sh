#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016 # the code is for another shell
# The shell functions and small commands where something is missing, refuses or
# has another name on this system. Every program they call is a stand-in.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

FUNCS="$REPO_ROOT/defaults/.chezmoitemplates/functions"
BINS="$REPO_ROOT/defaults/dot_local/bin"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" "$WORK/stubs"
dot_fixture_basebin "$WORK/base" od sort
rm -f "$WORK/base/curl" "$WORK/base/uuidgen"

# stub NAME BODY: a program that comes before the real ones.
stub() {
  printf '#!/bin/sh\n%s\n' "$2" >"$WORK/stubs/$1"
  chmod +x "${WORK:?}/stubs/$1"
}
# clean COMMAND...: run it with nothing of this session. Sets RC and OUT.
clean() {
  RC=0
  OUT="$(cd "$WORK/home" && env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/stubs:$WORK/base" TERM=dumb "$@" 2>&1)" || RC=$?
}
# fn FILE CODE: CODE with the function file loaded.
fn() { clean "$BASH" -c 'source "$1"; eval "$2"' _ "$FUNCS/$1" "$2"; }

test_start "options_go_to_the_real_program"
stub hexdump 'echo "hexdump[$*] $(cat)"'
stub size 'echo "size[$*]"; exit 3'
fn files/hexdump.sh 'echo piped | hexdump'
assert_equals "0|hexdump[] piped" "$RC|$OUT" "hexdump reads a pipe"
fn files/hexdump.sh 'hexdump -C file </dev/null'
assert_equals "0|hexdump[-C file] " "$RC|$OUT" "hexdump with its own options"
fn files/size.sh 'size -A program'
assert_equals "3|size[-A program]" "$RC|$OUT" "size, with its status"

test_start "a_missing_program_is_named"
fn curl/httpdebug.sh 'httpdebug https://example.com'
assert_equals 1 "$RC" "httpdebug fails"
assert_contains "'curl' command is required" "$OUT" "for want of curl"
fn system/hstats.sh 'enable -n history; hstats'
assert_equals 1 "$RC" "hstats fails"
assert_contains "'history' command is not available" "$OUT" "for want of history"

test_start "a_rename_that_fails_is_said_so"
stub mv 'exit 1'
for case in lowercase snakecase; do
  : >"$WORK/home/My File"
  fn "text/$case.sh" "$case 'My File'"
  assert_contains "Failed to rename 'My File'" "$OUT" "$case"
  assert_not_contains "Renamed" "$OUT" "$case claims nothing"
done

test_start "an_old_backup_that_stays_is_said_so"
stub rm 'exit 1'
mkdir -p "$WORK/home/backups"
: >"$WORK/home/backups/backup_2.tar"
: >"$WORK/home/backups/backup_1.tar"
fn files/backup.sh 'BACKUP_DIR="$HOME/backups" KEEP=1; _backup_prune'
assert_equals "[ERROR] Failed to remove old backup '$WORK/home/backups/backup_1.tar'." "$OUT" "the older one, by name"
rm -f "$WORK/stubs/rm" "$WORK/stubs/mv"

test_start "logout_brings_its_messages"
fn misc/logout.sh 'type log_error'
assert_contains "log_error is a function" "$OUT" "from utils/logging.sh beside it"

test_start "commands_without_their_argument"
stub grep 'exit 0'
clean "$BASH" "$BINS/executable_win"
assert_equals "1|Usage: win <windows_command> [args]" "$RC|$OUT" "win on WSL"
rm -f "$WORK/stubs/grep"
clean "$BASH" "$BINS/executable_mkscript"
assert_equals 1 "$RC" "mkscript"
assert_contains "Usage: mkscript" "$OUT" "shows how to use it"

test_start "open_on_a_mac"
stub uname 'echo Darwin'
stub my-opener 'echo "my-opener $*"'
clean DOT_OPENER=my-opener "$BASH" "$BINS/executable_open" 'a file'
assert_equals "0|open: a file
my-opener a file" "$RC|$OUT" "with an opener of your own"
clean "$BASH" -c 'function /usr/bin/open { echo "the open of macOS: $*"; }; source "$@"' _ "$BINS/executable_open" 'a file'
assert_equals "0|open: a file
the open of macOS: a file" "$RC|$OUT" "with macOS's"
rm -f "$WORK/stubs/uname"

test_start "dtags_where_sort_knows_no_versions"
stub curl 'exit 0'
stub jq 'printf "10.1\n9.2\n9.10\n"'
stub sort 'case "$1" in -V) exit 2 ;; esac; exec /usr/bin/sort "$@"'
clean "$BASH" "$BINS/executable_dtags" alpine
assert_equals "0|9.2
9.10
10.1" "$RC|$OUT" "sorts by each number"
rm -f "$WORK/stubs/sort"

test_start "bookmarks_on_a_terminal"
stub gum 'echo "gum $*"; cat'
mkdir -p "$WORK/home/.config/dotfiles"
clean "$BASH" "$BINS/executable_bm" add here "$WORK/home"
cat >"$WORK/terminal.py" <<'EOF'
import os, pty, sys
sys.exit(os.waitstatus_to_exitcode(pty.spawn(sys.argv[1:], lambda fd: os.read(fd, 1024))))
EOF
clean "$(command -v python3)" "$WORK/terminal.py" "$BASH" "$BINS/executable_bm" list </dev/null
assert_contains "gum table --columns Name,Path" "$OUT" "are shown as a table"
assert_contains "$WORK/home" "$OUT" "with their folder"

print_summary
