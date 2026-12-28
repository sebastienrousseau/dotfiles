#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# scripts/tools/cmatrix.sh and pipes.sh: the options cmatrix gets from the
# environment, and what pipes draws, clears and restores when a key ends it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-screensavers.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/host" "$WORK/stubs"
ln -s "$(type -P bash)" "$WORK/host/bash"
printf '#!/bin/sh\necho "cmatrix $*"\nexit 5\n' >"$WORK/stubs/cmatrix"
printf '#!/bin/sh\necho "<stty $1>"\n' >"$WORK/stubs/stty"
printf '#!/bin/sh\necho "<clear>"\n' >"$WORK/stubs/clear"
printf '#!/bin/sh\n' >"$WORK/stubs/sleep"
# A 5 by 3 terminal; the other tput commands leave a mark.
printf '#!/bin/sh\ncase "$1" in cols) echo 5 ;; lines) echo 3 ;; *) echo "<tput $1>" ;; esac\n' >"$WORK/stubs/tput"
chmod +x "$WORK"/stubs/*

saver() { # PATH ARGS...
  local path="$1"
  shift
  RC=0
  OUT="$(PATH="$path" bash "$REPO_ROOT/scripts/tools/cmatrix.sh" "$@" 2>&1)" || RC=$?
}

test_start "cmatrix_options"
saver "$WORK/stubs:$PATH" -s
assert_equals "5:cmatrix -b -C green -s" "$RC:$OUT" "green by default; its exit code is returned"
DOTFILES_CMATRIX_COLOR=red DOTFILES_CMATRIX_RAINBOW=1 DOTFILES_CMATRIX_ASYNC=1 saver "$WORK/stubs:$PATH"
assert_equals "5:cmatrix -b -C red -r -a" "$RC:$OUT" "colour, rainbow and async from the environment"
saver "$WORK/host"
assert_equals "1:cmatrix not installed. Install it via brew/apt." "$RC:$OUT" "says when it is missing"

if [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
  echo "  (skip) pipes: bash 3.2 has no fractional read timeout, so no key ends it"
  print_summary
  exit
fi

# pipes RANDOM: one frame with that number for every random choice (a file in
# BASH_ENV makes RANDOM a plain variable), ended by a line on stdin.
pipes() {
  printf '%s\nunset RANDOM\nRANDOM=%s\n' "${BASH_ENV:+source \"$BASH_ENV\"}" "$1" >"$WORK/env"
  RC=0
  OUT="$(echo | BASH_ENV="$WORK/env" PATH="$WORK/stubs:$PATH" bash "$REPO_ROOT/scripts/tools/pipes.sh" 2>&1)" || RC=$?
}

test_start "pipes_draws_until_a_key"
pipes 0
assert_equals "0" "$RC" "a key ends it with 0"
expected="$(printf '%b\n' '<tput civis>' '<stty -echo>' '<clear>' \
  '\033[1;1H\033[31m|\033[0m<tput cnorm>' '<stty echo>' '<clear>')"
assert_equals "$expected" "$OUT" "one symbol, then cursor, echo and screen are restored"

test_start "pipes_clears_at_the_edges"
pipes 32009
assert_contains $'\e[3;5H\e[36m┐\e[0m<clear>\n<clear>\n<clear>\n<tput cnorm>' "$OUT" \
  "at the last row, at the last column, and now and then"

print_summary
