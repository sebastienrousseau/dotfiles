#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The programs in ~/.local/bin on a machine that has less, or more, than most:
# no kernel to ask for an identifier, another sed, no dotfiles, a terminal.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"
BIN="$REPO_ROOT/defaults/dot_local/bin"

# stand_in NAME BODY: the program NAME in $WORK/bin, which is first on PATH.
mkdir -p "$WORK/bin" "$WORK/home"
stand_in() {
  printf '#!/bin/sh\n%s\n' "$2" >"$WORK/bin/$1"
  chmod +x "${WORK:?}/bin/$1"
}
# start FILE ARGS...: a program of the repository, or a copy, in an empty home.
start() {
  RC=0
  OUT="$(cd "$WORK/home" && HOME="$WORK/home" PATH="$WORK/bin:$PATH" NO_COLOR=1 "$BASH" "$@" 2>&1 </dev/null)" || RC=$?
}

test_start "an_identifier_comes_from_random_bytes_at_last"
trace_moved "$BIN/executable_uuid" "$WORK/uuid" /proc/sys/kernel/random/uuid "$WORK/none"
sed 's/command -v uuidgen/command -v no-such-uuidgen/' "$WORK/uuid" >"$WORK/uuid.other" && mv "$WORK/uuid.other" "$WORK/uuid"
start "$WORK/uuid"
first="$OUT"
start "$WORK/uuid"
assert_true '[[ "$OUT" =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]]' "in the form of one"
assert_not_equals "$first" "$OUT" "and another each time"
# The od of Ubuntu 26.04 writes line by line; what stops reading early ends it.
real_od="$(type -P od)"
stand_in od "'$real_od' \"\$@\" | while IFS= read -r line; do echo \"\$line\" || exit 1; sleep 0.05; done || exit 1"
start "$WORK/uuid"
rm "${WORK:?}/bin/od"
assert_equals "0" "$RC" "with an od that writes line by line"
assert_true '[[ "$OUT" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-8[0-9a-f]{3}-[0-9a-f]{12}$ ]]' "a random one, version 4"

test_start "antigravity_starts_without_the_loaders_of_node"
stand_in antigravity 'echo "[$NODE_OPTIONS] $*"'
trace_moved "$BIN/executable_antigravity" "$WORK/antigravity" /usr/bin/antigravity "$WORK/bin/antigravity"
RC=0
OUT="$(NODE_OPTIONS=--require=x "$BASH" "$WORK/antigravity" --new "a b" 2>&1)" || RC=$?
assert_equals "0|[] --new a b" "$RC|$OUT" "and gets every word"

test_start "a_question_without_the_dotfiles_says_what_to_set"
stand_in chezmoi 'exit 1'
RC=0
OUT="$(cd "$WORK/home" && HOME="$WORK/home" DOTFILES_DIR='' PATH="$WORK/bin:$PATH" "$BASH" "$REPO_ROOT/plugins/ai/libexec/ask.sh" why 2>&1)" || RC=$?
assert_equals "1|dot ai ask: the dotfiles were not found. Set DOTFILES_DIR to their folder." "$RC|$OUT" "and stops"

test_start "the_load_of_zsh_is_averaged_over_its_runs"
stand_in zsh 'n=$(cat n 2>/dev/null || echo 0); echo $((n + 2)) >n; echo $((n + 2))'
start "$BIN/executable_dot-load-benchmark" 3
assert_equals "0|dot load benchmark (runs=3)
  run 1: 2.0 ms
  run 2: 4.0 ms
  run 3: 6.0 ms
avg: 4 ms" "$RC|$OUT" "each run is shown"

test_start "programs_use_colours_at_a_terminal"
grey=$'\033[90m' green=$'\033[32m'
OUT="$(TERM=xterm at_terminal "" env -u NO_COLOR "$BASH" "$BIN/executable_epoch" --help)"
assert_contains "$grey" "$OUT" "epoch"
hash="$("$BASH" "$BIN/executable_hashsum" abc 2>/dev/null | grep -oE '[0-9a-f]{64}' | head -1)"
assert_equals ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad "$hash" "the hash of abc"
OUT="$(TERM=xterm at_terminal "" env -u NO_COLOR "$BASH" "$BIN/executable_hashsum" -c "$hash" abc)"
assert_contains "$green" "$OUT" "hashsum"
OUT="$(TERM=dumb at_terminal "" env -u NO_COLOR "$BASH" "$BIN/executable_hashsum" -c "$hash" abc)"
assert_not_contains "$green" "$OUT" "but not at one without colours"

test_start "an_agent_opens_where_the_pane_is"
mkdir -p "$WORK/home/of the pane"
stand_in tmux 'case "$*" in
  "display-message -p -t %3 "*) echo "$HOME/of the pane" ;;
  display-message*) exit 1 ;;
  *) echo "$*" ;;
esac'
start "$BIN/executable_tmux-ai" launch claude %3
assert_contains "-c $WORK/home/of the pane" "$OUT" "the menu names a pane, and tmux says its folder"
start "$BIN/executable_tmux-ai" launch claude %4
assert_contains "-c $WORK/home " "$OUT " "a pane that is gone leaves the folder it was started in"

test_start "a_day_ago_is_the_same_without_the_clock_of_bash"
with_functions defaults/dot_local/bin/executable_tmux-status agent_cutoff 'agent_cutoff; one="$cutoff"; unset EPOCHSECONDS; agent_cutoff
  echo "$(($(date -u -d "$cutoff" +%s 2>/dev/null || date -u -j -f %Y-%m-%dT%H:%M:%SZ "$cutoff" +%s) / 100 - $(date +%s) / 100)) ${#one} ${#cutoff}"'
assert_true '[[ "$OUT" == "-864 20 20" || "$OUT" == "-865 20 20" ]]' "as date says it: $OUT"

test_start "another_sed_gets_the_words_it_needs"
with_functions plugins/theme/libexec/dot-theme-sync _sed_i 'sed() { [[ "$1" != --version ]] || return 1; printf "[%s]" "$@"; }; _sed_i s/a/b/ file; echo
  sed() { [[ "$1" != --version ]] || return 0; printf "[%s]" "$@"; }; _sed_i s/a/b/ file; rc=0; _sed_i one || rc=$?; echo "$rc"'
assert_equals "0|[-i][][s/a/b/][file]
[-i][s/a/b/][file]1" "$RC|$OUT" "BSD's an empty suffix, GNU's none, and nobody a lone word"

test_start "nix_is_used_as_soon_as_it_is_installed"
stand_in curl 'while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; esac; shift; done; echo "echo installed >&2; : >\"$HOME/installed\"" >"$out"'
sum="$(HOME="$WORK/home" "$WORK/bin/curl" -o "$WORK/installer" && { sha256sum "$WORK/installer" 2>/dev/null || shasum -a 256 "$WORK/installer"; } | cut -d' ' -f1)"
mkdir -p "$WORK/nix/var/nix/profiles/default/etc/profile.d"
echo 'echo "profile read"; exit 7' >"$WORK/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh"
trace_moved "$REPO_ROOT/bin/dot-bootstrap" "$WORK/bootstrap" /nix/var "$WORK/nix/var"
sed -e "s/^NIX_INSTALLER_SHA256=.*/NIX_INSTALLER_SHA256=\"$sum\"/" -e 's/command -v nix /command -v no-such-nix /' "$WORK/bootstrap" >"$WORK/bootstrap.other" && mv "$WORK/bootstrap.other" "$WORK/bootstrap"
start "$WORK/bootstrap"
assert_equals "7" "$RC" "its profile is read in the same shell"
assert_contains "profile read" "$OUT" "after the installer"
assert_file_exists "$WORK/home/installed" "which ran"

print_summary
