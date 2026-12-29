#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The functions that run a script of the checkout (pipes, banner, cmatrix,
# emoji, rainbow): which checkout they look in, that arguments and the exit
# code pass through, and what happens when the script is not there.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FUNCTIONS="$REPO_ROOT/defaults/.chezmoitemplates/functions"
WORK="$(mktemp -d -t dot-wrappers.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/checkout/scripts/tools" "$WORK/home/.local/share/chezmoi/scripts/tools" \
  "$WORK/empty" "$WORK/stubs"
printf '#!/bin/sh\necho "real cmatrix $*"\n' >"$WORK/stubs/cmatrix"
chmod +x "$WORK/stubs/cmatrix"

# run CHECKOUT FUNCTION FILE ARGS...: call the function; sets OUT and RC.
run() {
  local checkout="$1" name="$2" file="$3"
  shift 3
  RC=0
  OUT="$(DOTFILES_DIR="$checkout" HOME="$WORK/home" PATH="$WORK/stubs:$PATH" \
    bash -c 'source "$1"; name="$2"; shift 2; "$name" "$@"' _ "$FUNCTIONS/$file" "$name" "$@" \
    <<<"from stdin" 2>&1)" || RC=$?
}

while read -r name file script; do
  test_start "${name}_runs_the_checkout_script"
  printf '#!/bin/sh\necho "checkout $*"\nexit 3\n' >"$WORK/checkout/scripts/tools/$script"
  printf '#!/bin/sh\necho "chezmoi $*"\n' >"$WORK/home/.local/share/chezmoi/scripts/tools/$script"
  chmod +x "$WORK/checkout/scripts/tools/$script" "$WORK/home/.local/share/chezmoi/scripts/tools/$script"
  run "$WORK/checkout" "$name" "$file" "two words" -x
  assert_equals "3:checkout two words -x" "$RC:$OUT" "with the arguments, and returns its exit code"
  run "$WORK/no-such-folder" "$name" "$file" one
  assert_equals "0:chezmoi one" "$RC:$OUT" "chezmoi's checkout when DOTFILES_DIR is not a folder"
done <<'EOF'
pipes misc/pipes.sh pipes.sh
banner interactive/banner.sh figlet-banner.sh
cmatrix interactive/cmatrix.sh cmatrix.sh
emoji interactive/emoji.sh emoji-picker.sh
rainbow interactive/rainbow.sh lolcat-wrap.sh
EOF

test_start "a_missing_script_is_named"
run "$WORK/empty" pipes misc/pipes.sh
assert_equals "1:pipes script not found. Expected: $WORK/empty/scripts/tools/pipes.sh" "$RC:$OUT" "pipes"
run "$WORK/empty" banner interactive/banner.sh
assert_equals "1:Banner script not found. Expected: $WORK/empty/scripts/tools/figlet-banner.sh" "$RC:$OUT" "banner"
run "$WORK/empty" emoji interactive/emoji.sh
assert_equals "1:Emoji picker not found. Expected: $WORK/empty/scripts/tools/emoji-picker.sh" "$RC:$OUT" "emoji"

test_start "or_replaced"
run "$WORK/empty" cmatrix interactive/cmatrix.sh -s
assert_equals "0:real cmatrix -s" "$RC:$OUT" "cmatrix runs the program itself"
run "$WORK/empty" rainbow interactive/rainbow.sh
assert_equals "0:from stdin" "$RC:$OUT" "rainbow passes the text through"

print_summary
