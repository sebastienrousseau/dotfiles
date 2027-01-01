#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# `dot theme rebuild` started by the bash 3.2 of macOS: it goes on in a newer
# bash when there is one, and says what to install when there is none.
# Where there is no old bash, this one is taken for one.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

OLD=""
for candidate in "$BASH" /bin/bash; do
  # shellcheck disable=SC2016
  [[ -n "$OLD" ]] || ! "$candidate" -c '((BASH_VERSINFO[0] < 4))' || OLD="$candidate"
done
VERSION=BASH_VERSINFO
[[ -n "$OLD" ]] || OLD="$BASH" VERSION=OLD_VERSION

WORK="$(mktemp -d "${TMPDIR:-/tmp}/old-bash.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/none" "$WORK/new" "$WORK/brew/bin"
# A newer bash that says yes to the question about its version, and what it was
# asked to run otherwise.
printf '#!/bin/sh\n[ "$1" = -c ] || echo "$0 runs $*"\n' >"$WORK/new/bash"
chmod +x "${WORK:?}/new/bash"
cp "$WORK/new/bash" "$WORK/brew/bin/bash"
ln -s "$OLD" "$WORK/none/bash"
# The two folders it looks in first, empty: a Mac of a developer has them.
sed -e "s|/opt/homebrew/|$WORK/opt/|" -e "s|/usr/local/|$WORK/local/|" -e "s|BASH_VERSINFO|$VERSION|g" \
  "$REPO_ROOT/plugins/theme/libexec/rebuild-themes.sh" >"$WORK/rebuild.sh"
trace_as "$WORK/rebuild.sh" "$REPO_ROOT/plugins/theme/libexec/rebuild-themes.sh"

# rebuild FOLDER [NAME=VALUE]: sets OUT, ERR and RC. The messages are passed on:
# with them goes the trace of a bash that has no other place for it.
rebuild() {
  RC=0
  OUT="$(env -i "${TRACE_ENV[@]}" OLD_VERSION=3 HOME="$WORK" HOMEBREW_PREFIX="$WORK/local" PATH="$1" "${@:2}" "$OLD" "$WORK/rebuild.sh" --only "two words" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
  cat "$WORK/err" >&2
}

test_start "it_goes_on_in_a_newer_bash"
rebuild "$WORK/new"
assert_equals "0|$WORK/new/bash runs $WORK/rebuild.sh --only two words" "$RC|$OUT" "the one on the PATH, with the same words"
rebuild "$WORK/none" HOMEBREW_PREFIX="$WORK/brew"
assert_equals "0|$WORK/brew/bin/bash runs $WORK/rebuild.sh --only two words" "$RC|$OUT" "or that of Homebrew, wherever it is"

test_start "without_one_it_says_what_to_install"
rebuild "$WORK/none"
assert_equals "1|" "$RC|$OUT" "it builds nothing"
assert_contains "'dot theme rebuild' needs bash >= 4" "$ERR" "it says why"
assert_contains "brew install bash" "$ERR" "and how to go on"
assert_contains "Nothing was changed" "$ERR" "and that all is as it was"

print_summary
