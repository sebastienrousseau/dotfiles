#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/theme/install-catppuccin-themes.sh: what each component name
# installs. A stub git clones a small local tree, sudo is refused, and HOME is
# a temporary folder.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

INSTALLER="$REPO_ROOT/scripts/theme/install-catppuccin-themes.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/catppuccin-all.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
dot_fixture_basebin "$WORK/base"
STUBS="$WORK/stubs"
mkdir -p "$STUBS"
cat >"$STUBS/git" <<'STUB'
#!/bin/sh
[ "$1" = clone ] || exit 0
dir="${3:-$(basename "$2" .git)}"
case "$2" in
  */gtk.git) mkdir -p "$dir/themes/Catppuccin-Mocha-Standard-Blue-Dark" ;;
  */papirus-icon-theme.git) mkdir -p "$dir/Papirus-Dark" ;;
  */gnome.git) mkdir -p "$dir/themes/Catppuccin-Latte" ;;
  */wallpapers.git) mkdir -p "$dir/os" "$dir/misc" && : >"$dir/os/arch-mocha.png" ;;
  *) mkdir -p "$dir" ;;
esac
STUB
for tool in sudo curl; do printf '#!/bin/sh\nexit 1\n' >"$STUBS/$tool"; done
chmod +x "${STUBS:?}"/*

# install [component]: run in a fresh HOME; sets OUT, RC and TREE, the files
# and folders it left under HOME.
install() {
  local home
  home="$(mktemp -d "$WORK/home.XXXXXX")"
  RC=0
  OUT="$(env -i HOME="$home" PATH="$STUBS:$WORK/base" XDG_CURRENT_DESKTOP=none \
    bash "$INSTALLER" "$@" 2>&1 </dev/null)" || RC=$?
  TREE="$(cd "$home" && find . -mindepth 2 | sort)"
}

test_start "catppuccin_components_install_only_themselves"
install gtk
assert_equals "0|./.themes/Catppuccin-Mocha-Standard-Blue-Dark" "$RC|$TREE" "gtk"
assert_contains "Theme Catppuccin-Latte-Standard-Blue-Light not found in repository" "$OUT" "a missing variant is reported"
assert_contains "GTK theme cache refreshed" "$OUT" "gtk refreshes the cache"
install icons
assert_equals "0|./.icons/Papirus-Dark" "$RC|$TREE" "icons"
install shell
assert_equals "0|./.themes/Catppuccin-Latte" "$RC|$TREE" "shell"
install cursors
assert_equals "0|" "$RC|$TREE" "cursors, when the repository has none built"
install wallpapers
assert_equals 0 "$RC" "wallpapers"
assert_contains "./.local/share/backgrounds/catppuccin/cat_mocha.png" "$TREE" "without sudo they go under HOME"
install refresh
assert_equals "0|" "$RC|$TREE" "refresh installs nothing"

test_start "catppuccin_help_and_unknown_component"
install help
assert_equals 0 "$RC" "help succeeds"
assert_contains "[install|gtk|icons|cursors|shell|wallpapers|refresh|help]" "$OUT" "and lists the components"
install nope
assert_equals 1 "$RC" "an unknown component is refused"
assert_contains "Unknown option: nope" "$OUT" "and named"

print_summary
