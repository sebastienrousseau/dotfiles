#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # the code in quotes is for the shells under test
# An alias for a program that a computer may not have exists where the program
# does and nowhere else, in bash and in zsh: python.aliases.sh, fonts.aliases.sh
# and ssh-config.aliases.sh. And what the servers of python.aliases.sh and
# openssl-server.aliases.sh, and du.aliases.sh, run with the words they get.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/optional-aliases.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
mkdir -p "$WORK/some" "$WORK/all"
# Every stand-in prints how it was called.
printf '#!/bin/sh\necho "${0##*/} $*"\n' >"$WORK/stub"
chmod +x "${WORK:?}/stub"
stand_ins() {
  local folder="$1" name
  shift
  for name in "$@"; do ln -s "$WORK/stub" "$folder/$name"; done
}
stand_ins "$WORK/some" python3 pip3 du openssl uname
stand_ins "$WORK/all" python3 ipython autopep8 pylint black mypy pytest ruff fc-list ssh-audit nmap
ln -s "$(type -P grep)" "$WORK/some/grep"

# after FILE PATH CODE: what CODE prints after the alias file, in $SH.
after() {
  env -i "${TRACE_ENV[@]}" HOME="$WORK" PATH="$2" "$SH" -c '. "$1"; eval "$2"' _ "$ALIASES/$1" "$3" 2>&1
}
# defined FILE PATH NAME...: those of the names that are aliases, with their text.
defined() {
  local file="$1" path="$2"
  shift 2
  after "$file" "$path" "for name in $*; do alias \"\$name\" 2>/dev/null; done; :" | sed "s/^alias //; s/'//g" | tr '\n' ';'
}

optional_programs() {
  test_start "${NAME}_an_alias_needs_its_program"
  assert_equals "black=python -m black;mypy=python -m mypy;pytest=python -m pytest;ruff=python -m ruff;" \
    "$(defined python/python.aliases.sh "$WORK/some" ipy pep8 lint black mypy pytest ruff)" "Python runs those it may have as a module"
  assert_equals "ipy=ipython;pep8=autopep8;lint=pylint;" \
    "$(defined python/python.aliases.sh "$WORK/all" ipy pep8 lint black mypy pytest ruff)" "and the program itself is used where it is"
  assert_equals "" "$(defined fonts/fonts.aliases.sh "$WORK/some" list-fonts)" "no list without fc-list"
  assert_equals "list-fonts=fc-list : family | sort | uniq;" "$(defined fonts/fonts.aliases.sh "$WORK/all" list-fonts)" "and one with it"
  assert_equals "" "$(defined security/ssh-config.aliases.sh "$WORK/some" sshkeyaudit sshscan)" "no scan without its tools"
  assert_equals "sshkeyaudit=ssh-audit;sshscan=nmap -p 22 --script ssh-auth-methods;" \
    "$(defined security/ssh-config.aliases.sh "$WORK/all" sshkeyaudit sshscan)" "and both with them"
}

servers() {
  test_start "${NAME}_a_server_is_for_this_computer_unless_asked"
  assert_equals "python3 -m http.server --bind 127.0.0.1 8000" "$(after python/python.aliases.sh "$WORK/some" python_serve)" "nobody else reads the folder"
  assert_contains "everybody on this network can read the files" "$(after python/python.aliases.sh "$WORK/some" 'python_serve --network 81')" "a warning before the others do"
  assert_contains "python3 -m http.server --bind 0.0.0.0 81" "$(after python/python.aliases.sh "$WORK/some" 'python_serve --network 81')" "at the port that was asked for"
  assert_equals "Usage: python_serve [PORT] [--network]
1" "$(after python/python.aliases.sh "$WORK/some" 'python_serve --netwrk; echo $?')" "a mistake starts none"
  assert_equals "openssl s_server -cert c -key k -accept 127.0.0.1:99" "$(after security/openssl-server.aliases.sh "$WORK/some" 'sslserver c k 99')" "a port alone"
  assert_equals "openssl s_server -cert c -key k -accept [::1]:99" "$(after security/openssl-server.aliases.sh "$WORK/some" 'sslserver c k "[::1]:99"')" "an address stays"
  assert_equals "sslserver: everybody on this network can connect to port 99. Press Ctrl-C to stop.
openssl s_server -cert c -key k -accept 99" "$(after security/openssl-server.aliases.sh "$WORK/some" 'sslserver c k 0.0.0.0:99')" "every address is a warning"
}

disk_usage() {
  local code='. "$1"; dot_du -s a; dot_du --apparent-size a'
  test_start "${NAME}_du_is_readable_at_a_terminal_only"
  assert_equals "du -s a
du --apparent-size a" "$(after disk-usage/du.aliases.sh "$WORK/some" 'dot_du -s a; dot_du --apparent-size a')" "a pipe gets the numbers it can sort"
  assert_equals "du -h -s a
du --apparent-size a" "$(at_terminal "" env -i "${TRACE_ENV[@]}" PATH="$WORK/some" "$SH" -c "$code" _ "$ALIASES/disk-usage/du.aliases.sh")" \
    "a person gets units, unless the words say what to print"
}

shells=("$BASH")
! zsh="$(type -P zsh)" || shells+=("$zsh")
for SH in "${shells[@]}"; do
  NAME="${SH##*/}"
  optional_programs
  servers
  disk_usage
done

print_summary
