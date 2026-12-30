#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# What a few aliases do on a machine, or in a shell, that this one is not:
# macOS, zsh, a server open to the network, a disk instead of a file.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"
A=defaults/.chezmoitemplates/aliases

test_start "a_backup_has_the_ending_of_its_format"
with_lib "$A/archives/archives.aliases.sh" '
  compress() { echo "$1 of $2 into ${3#*-backup-*-*.}"; }
  date() { echo 20260101-000000; }
  touch notes
  for format in tbz2 txz; do backup notes "$format"; done'
assert_equals "0|tbz2 of notes into tar.bz2
Backup created: notes-backup-20260101-000000.tar.bz2
txz of notes into tar.xz
Backup created: notes-backup-20260101-000000.tar.xz" "$RC|$OUT" "with bzip2 and with xz"

test_start "the_cd_help_tells_a_mac_what_is_missing_there"
for system in Darwin Linux; do
  with_lib "$A/cd/cd-help.aliases.sh" "DOTFILES_OS=$system; cd_aliases_help"
  assert_equals "0|$([[ "$system" == Linux ]] || echo 1)" "$RC|$(grep -c 'not supported on macOS' <<<"$OUT" | grep -v '^0$')" "on $system"
done

test_start "the_history_of_zsh_shows_when"
with_lib "$A/default/default.aliases.sh" '
  shopt -s expand_aliases
  fc() { echo "fc $*"; }
  ZSH_VERSION=5.9 _default_general_aliases
  alias history
  dot_history
  dot_history -5'
assert_equals "0|alias history='dot_history'
fc -il 1
fc -il -5" "$RC|$OUT" "all of it, or what was asked for"

test_start "a_test_server_says_who_can_reach_it"
for where in 4433 "[::1]:4433" 0.0.0.0:4433 192.0.2.7:4433; do
  with_lib "$A/security/openssl-server.aliases.sh" "openssl() { echo \"openssl \$*\"; }; sslserver cert key '$where'"
  case "$where" in
    4433) want="openssl s_server -cert cert -key key -accept 127.0.0.1:4433" ;;
    "[::1]:4433") want="openssl s_server -cert cert -key key -accept [::1]:4433" ;;
    0.0.0.0:4433) want="sslserver: everybody on this network can connect to port 4433. Press Ctrl-C to stop.
openssl s_server -cert cert -key key -accept 4433" ;;
    *) want="sslserver: everybody on this network can connect to port 4433. Press Ctrl-C to stop.
openssl s_server -cert cert -key key -accept 192.0.2.7:4433" ;;
  esac
  assert_equals "0|$want" "$RC|$OUT" "at $where"
done

test_start "a_disk_is_named_as_one"
disk="$(find /dev -maxdepth 1 -type b 2>/dev/null | head -n 1)"
if [[ -n "$disk" ]]; then
  with_lib "$A/chmod/chmod.aliases.sh" "_perm_file_type '$disk'; _perm_file_type /dev/null; _perm_file_type ."
  assert_equals "0|Block device
Character device
Directory" "$RC|$OUT" "and other things by their own names"
else
  test_skip "there is no disk in /dev"
fi

test_start "a_login_finds_homebrew_once"
mkdir -p "$WORK/brew/bin"
sed "s|/opt/homebrew|$WORK/brew|g" "$REPO_ROOT/defaults/dot_profile" >"$WORK/profile"
trace_as "$WORK/profile" "$REPO_ROOT/defaults/dot_profile"
_in_new_home "$WORK/profile" 'echo "$PATH"; "$BASH" -c "source \"\$1\"; echo \"\$PATH\"" _ "$1"'
first="$(sed -n 1p <<<"$OUT")"
assert_equals "0|yes|$first" "$RC|$([[ ":$first:" == *":$WORK/brew/bin:$WORK/brew/sbin:"* ]] && echo yes)|$(sed -n 2p <<<"$OUT")" \
  "with its programs in PATH, and a second login adds nothing"

# python.aliases.sh put /opt/homebrew/bin first again, before mise and
# ~/.local/bin, each time it was read. No Homebrew needed to see it: the name
# of a function with a / in it is found like a program.
test_start "the_python_aliases_leave_path_alone"
with_lib "$A/python/python.aliases.sh" 'PATH=/first:/usr/bin; function /opt/homebrew/bin/python3 { :; }; source "$1"; echo "$PATH"'
assert_equals "0|/first:/usr/bin" "$RC|$OUT" "with a python3 of Homebrew's there"

print_summary
