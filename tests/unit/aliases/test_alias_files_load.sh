#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# Loads every alias file as a profile does: in bash (and macOS's bash 3.2) and
# zsh, on Linux and macOS, with a stand-in for each command it looks for. Each
# must load without an error and define something on one of the two systems.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
STUBS="${WORK:?}/stubs"
mkdir -p "$STUBS" "${WORK:?}/home"

# The commands the files ask for with `command -v`.
printf '#!/bin/sh\nexit 0\n' >"${WORK:?}/stub"
chmod +x "${WORK:?}/stub"
while IFS= read -r tool; do
  cp "${WORK:?}/stub" "${STUBS:?}/$tool"
done < <(grep -rhoE "command -v '?[a-z][a-z0-9_-]*" "$ALIASES" | sed -E "s/command -v '?//" | sort -u |
  grep -vxE 'bash|zsh|sh|uname|sed|awk|grep|date|cat')

# load SHELL OSTYPE FILE: "rc=N new=N", or what the shell printed.
load() {
  env -i HOME="$WORK/home" PATH="$STUBS:/usr/bin:/bin" TERM=dumb DOTFILES_DIR="$REPO_ROOT" \
    DOTFILES_SAFE_ALIASES=1 "$1" -c '
    count() { { alias; typeset -f; export; } | wc -l; }
    OSTYPE="$1" before="$(count)"
    . "$2" >/dev/null; rc=$?
    echo "rc=$rc new=$(($(count) - before))"' _ "$2" "$3" 2>&1 </dev/null
}

SHELLS=("$(command -v bash)")
[[ ! -x /bin/bash || /bin/bash -ef "${SHELLS[0]}" ]] || SHELLS+=(/bin/bash)
! command -v zsh >/dev/null 2>&1 || SHELLS+=("$(command -v zsh)")

check_shell() { # sets FAILED and SEEN
  local shell="$1" file name system out defined
  FAILED="" SEEN=0
  while IFS= read -r file; do
    name="${file#"$ALIASES"/}" defined=0
    SEEN=$((SEEN + 1))
    for system in linux-gnu darwin24; do
      out="$(load "$shell" "$system" "$file")"
      [[ "$out" =~ ^rc=0\ new=(-?[0-9]+)$ ]] || {
        FAILED+="$name ($system): $out"$'\n'
        continue
      }
      ((BASH_REMATCH[1] <= 0)) || defined=1
    done
    ((defined)) || FAILED+="$name: defines nothing"$'\n'
  done < <(find "$ALIASES" -name '*.aliases.sh' | sort)
}

for shell in "${SHELLS[@]}"; do
  check_shell "$shell"
  test_start "alias_files_load_in_${shell##*/}"
  assert_equals "" "$FAILED" "$shell: all $SEEN load and define something"
  test_start "alias_files_found_for_${shell##*/}"
  assert_true '((SEEN > 80))' "$SEEN files"
done

# A `dot` alias for the dotfiles folder used to hide the command.
test_start "dot_is_the_command_once_it_is_installed"
mkdir -p "${WORK:?}/home/.local/bin"
cp "${WORK:?}/stub" "${WORK:?}/home/.local/bin/dot"
out="$(HOME="$WORK/home" bash --norc -c 'alias dot="cd /"; . "$1"; alias dot' _ "$ALIASES/configuration/configuration.aliases.sh" 2>&1)"
assert_equals "alias dot='$WORK/home/.local/bin/dot'" "$out" "over an older alias"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
