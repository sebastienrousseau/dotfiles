#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# plugins/theme/libexec/fonts/install-nerd-fonts.sh when there is no room for a font, or the
# list of fonts cannot be made again. Nothing is downloaded.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# fonts SCRIPT: SCRIPT with the functions that install a font on Linux.
fonts() {
  with_functions plugins/theme/libexec/fonts/install-nerd-fonts.sh "font_unpack install_linux" 'FONT_BASE_URL=u FONT_CHECKSUM_URL=u
    ui_info() { :; }; ui_ok() { echo "$1"; }; ui_err() { echo "$1"; }; ui_warn() { echo "$2"; }
    download_verified_asset() { : >"$4"; }; unzip() { : >"$4/Hack.ttf"; }; fc-cache() { :; }; '"$1"
}

test_start "a_font_without_room_is_not_said_to_be_installed"
fonts 'mktemp() { [[ "$*" != *.fonts.part.* ]] || return 1; command mktemp "$@"; }; rc=0; install_linux Hack || rc=$?; echo "$rc"'
assert_equals "0|Unzip failed
1" "$RC|$OUT" "no folder to unpack it in"
fonts 'mktemp() { return 1; }; rc=0; install_linux Hack || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "none to load it into"

test_start "a_font_that_programs_find_later_is_installed"
fonts 'install_linux Hack; ls -A .local/share/fonts/HackNerdFont'
assert_equals "0|Installed
Hack.ttf" "$RC|$OUT" "without a warning when all went well"
fonts 'fc-cache() { return 1; }; install_linux Hack'
assert_equals "0|fc-cache failed: programs may find Hack later
Installed" "$RC|$OUT" "and with one when its cache could not be made"

print_summary
