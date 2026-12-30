#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# ~/.profile: what a login shell has after it, in bash and in each plain sh of
# this computer, and that every login shell gets it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-profile.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H" "$WORK/vim" "$WORK/nvim" "$WORK/less" "$WORK/none"
trace_copy "$REPO_ROOT/defaults/dot_profile" "$H/.profile"
for name in vim nvim less; do
  printf '#!/bin/sh\n' >"$WORK/$name/$name"
  chmod +x "${WORK:?}/$name/$name"
done

# login CODE [NAME=VALUE...]: what CODE says after ~/.profile, in $SH, on a PATH
# without any program.
SH="$BASH"
login() {
  local code="$1"
  shift
  env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/none" TERM=dumb "$@" "$SH" -c ". \"\$HOME/.profile\"; $code" 2>&1
}

shells=("$BASH")
for name in sh dash; do
  ! path="$(type -P "$name")" || shells+=("$path")
done
for SH in "${shells[@]}"; do
  name="${SH##*/}"
  test_start "${name}_the_folders_programs_use_are_set"
  folders='echo $XDG_CONFIG_HOME $XDG_CACHE_HOME $XDG_DATA_HOME $XDG_STATE_HOME'
  assert_equals "$H/.config $H/.cache $H/.local/share $H/.local/state" "$(login "$folders")" "each has its default"
  assert_equals "/a /b /c /d" "$(login "$folders" XDG_CONFIG_HOME=/a XDG_CACHE_HOME=/b XDG_DATA_HOME=/c XDG_STATE_HOME=/d)" \
    "and what was set stays"

  test_start "${name}_the_editor_is_the_best_one_there"
  assert_equals "vi vi" "$(login 'echo $EDITOR $VISUAL')" "vi, which every system has"
  assert_equals "vim vim" "$(login 'echo $EDITOR $VISUAL' PATH="$WORK/vim")" "vim before it"
  assert_equals "nvim nvim" "$(login 'echo $EDITOR $VISUAL' PATH="$WORK/vim:$WORK/nvim")" "nvim before that"

  test_start "${name}_less_is_the_pager_when_it_is_there"
  assert_equals "none" "$(login 'echo ${PAGER:-none}')" "without it, no pager is named"
  assert_equals "less|-R -F -X -i -M -S -x4|$H/.local/state/less/history" \
    "$(login 'echo "$PAGER|$LESS|$LESSHISTFILE"' PATH="$WORK/less")" "with it, its options and its history file"

  test_start "${name}_the_language_has_a_default"
  assert_equals "en_US.UTF-8 en_US.UTF-8" "$(login 'echo $LANG $LC_ALL')" "when none is set"
  assert_equals "fr_FR.UTF-8 C" "$(login 'echo $LANG $LC_ALL' LANG=fr_FR.UTF-8 LC_ALL=C)" "not over one that is"
  assert_equals "de_DE.UTF-8 de_DE.UTF-8" "$(login 'echo $LANG $LC_ALL' LANG=de_DE.UTF-8 2>/dev/null | tail -n 1)" "the one that is set, where no program can say what there is"
  mkdir -p "$WORK/locale"
  printf '#!/bin/sh\necho UTF-8\n' >"$WORK/locale/locale"
  chmod 755 "${WORK:?}/locale/locale"
  assert_equals "de_DE.UTF-8 none" "$(login 'echo $LANG ${LC_ALL:-none}' LANG=de_DE.UTF-8 PATH="$WORK/locale")" \
    "a language that this machine has stays, and no other is put over its formats"

  test_start "${name}_new_files_are_private_to_change"
  assert_contains "022" "$(login umask)" "others can read them, not write them"

  test_start "${name}_history_has_its_sizes"
  assert_equals "10000 20000 ignoreboth:erasedups" "$(login 'echo $HISTSIZE $HISTFILESIZE $HISTCONTROL')" "without ~/.bashrc"

  test_start "${name}_own_programs_come_first_on_path"
  own="$H/.local/bin:$H/bin:$WORK/none"
  brew=""
  [[ ! -d /opt/homebrew/bin ]] || brew="/opt/homebrew/bin:/opt/homebrew/sbin:"
  assert_equals "$brew$own" "$(login 'echo $PATH')" "the two folders of this home"
  mkdir -p "$H/.cargo/bin" "$H/go/bin"
  assert_equals "$H/go/bin:$H/.cargo/bin:$brew$own" "$(login 'echo $PATH')" "those of Rust and Go when they exist"
  assert_equals "$H/go/bin:$H/.cargo/bin:$brew$own" "$(login 'unset PROFILE_SOURCED; . ~/.profile; echo $PATH')" "each once"
  rm -rf "${H:?}/.cargo" "${H:?}/go"

  test_start "${name}_own_settings_and_nix_are_read"
  mkdir -p "$H/.nix-profile/etc/profile.d"
  echo 'export EDITOR=mine' >"$H/.profile.local"
  echo 'nix=here' >"$H/.nix-profile/etc/profile.d/nix.sh"
  assert_equals "mine here" "$(login 'echo $EDITOR $nix')" ".profile.local after the rest"
  rm -rf "${H:?}/.profile.local" "${H:?}/.nix-profile"

  # The mark against a second read was exported, so a login shell in another
  # one, which tmux starts, took itself for configured and had no ~/.bashrc.
  test_start "${name}_each_login_shell_reads_it"
  echo 'echo "local"' >"$H/.profile.local"
  assert_equals "local" "$(login '. ~/.profile')" "once"
  assert_equals "local|local" "$(login "\"$SH\" -c '. ~/.profile'" | paste -sd '|' -)" "and so does one that it starts"
  rm "$H/.profile.local"
done

test_start "bash_reads_bashrc_as_well"
SH="$BASH"
echo 'rc=read' >"$H/.bashrc"
assert_equals "read" "$(login 'echo $rc')" "a login bash has what a new terminal has"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
