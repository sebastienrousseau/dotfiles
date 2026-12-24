#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The Adwaita-Tray icon theme: scripts/theme/install-tray-icons.sh builds the
# white tray icons from the installed ones, the chezmoi hook runs it, and the
# GNOME script applies the theme.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

INSTALLER="$REPO_ROOT/scripts/theme/install-tray-icons.sh"
GNOME="$REPO_ROOT/scripts/theme/apply-gnome-theme.sh"
HOOK="$REPO_ROOT/defaults/run_onchange_after_38-tray-icons.sh.tmpl"
BASH_BIN="${BASH:-$(command -v bash)}"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/tray-icons.XXXXXX")" || exit 1
trap 'rm -rf "$WORK"' EXIT
SRC="$WORK/src"
mkdir -p "$SRC" "$WORK/empty" "$WORK/home/.config" "$WORK/bin"

# ── the builder ──────────────────────────────────────────────────────
for state in blue white black gray; do
  printf '<svg width="20" height="20" viewBox="0 0 334 334"><path d="m1 1" fill="#3e5fff"/></svg>\n' \
    >"$SRC/nordvpn-tray-$state.svg"
done
echo light >"$SRC/cachy-update-light.svg"
echo '<svg><path fill="#fff" d="a"/><path fill="#f93a30" d="b"/></svg>' >"$SRC/cachy-update_updates-available-light.svg"

build() { # <source dir> <data home>
  TRAY_ICON_SOURCE="$1" XDG_DATA_HOME="$2" "$BASH_BIN" "$INSTALLER"
}

test_start "builds_white_icons"
build "$SRC" "$WORK/data"
assert_equals 0 $? "the builder succeeds"
OUT="$WORK/data/icons/Adwaita-Tray/scalable/apps"
assert_equals '<svg width="20" height="20" viewBox="-29 -29 392 392"><path d="m1 1" fill="#ffffff"/></svg>' \
  "$(cat "$OUT/nordvpn-tray-blue.svg")" "connected is solid white and resized"
for state in white black gray; do
  assert_equals '<svg width="20" height="20" viewBox="-29 -29 392 392"><path d="m1 1" fill="none" stroke="#ffffff" stroke-width="28" stroke-linejoin="round"/></svg>' \
    "$(cat "$OUT/nordvpn-tray-$state.svg")" "$state is a full-strength outline"
done
assert_equals "light" "$(cat "$OUT/cachy-update-blue.svg")" "the light update icon replaces the blue one"
assert_equals '<svg><path fill="#ffffff" d="a"/><path fill="#ffffff" d="b"/></svg>' "$(cat "$OUT/cachy-update_updates-available-blue.svg")" \
  "the pending icon and its badge are white"

test_start "skips_applications_that_are_not_installed"
build "$WORK/empty" "$WORK/data-empty"
assert_equals 0 $? "no source icon is not an error"
assert_empty "$(find "$WORK/data-empty" -name '*.svg')" "no icon is written"

# ── the GNOME script ─────────────────────────────────────────────────
cat >"$WORK/bin/gsettings" <<STUB
#!$BASH_BIN
if [[ "\$1" == list-keys ]]; then echo color-scheme; else printf '%s\n' "\$*" >>"$WORK/calls"; fi
STUB
printf '#!%s\nexit 0\n' "$BASH_BIN" >"$WORK/bin/dconf"
printf '#!%s\necho "$GNOME_EXTENSIONS"\n' "$BASH_BIN" >"$WORK/bin/gnome-extensions"
chmod +x "$WORK/bin/gsettings" "$WORK/bin/dconf" "$WORK/bin/gnome-extensions"
mkdir -p "$WORK/home/.themes/Catppuccin-stub"

apply_gnome() { # <theme> [enabled extensions]
  : >"$WORK/calls"
  HOME="$WORK/home" PATH="$WORK/bin:$PATH" GNOME_EXTENSIONS="${2:-user-theme}" \
    "$BASH_BIN" "$GNOME" "$1" >"$WORK/out" 2>&1
}

test_start "gnome_script_applies_each_theme"
while read -r theme gtk cursor scheme; do
  apply_gnome "$theme"
  assert_equals 0 $? "$theme applies"
  calls="$(cat "$WORK/calls")"
  assert_contains "interface icon-theme Adwaita-Tray" "$calls" "$theme uses the shipped icon theme"
  assert_contains "interface gtk-theme $gtk" "$calls" "$theme sets the GTK theme"
  assert_contains "interface cursor-theme $cursor" "$calls" "$theme sets the cursor theme"
  assert_contains "interface color-scheme $scheme" "$calls" "$theme sets the color scheme"
done <<'CASES'
catppuccin-latte Catppuccin-Latte-Standard-Blue-Light Catppuccin-Latte-Blue prefer-light
catppuccin-frappe Catppuccin-Frappe-Standard-Blue-Dark Catppuccin-Frappe-Blue prefer-dark
catppuccin-macchiato Catppuccin-Macchiato-Standard-Blue-Dark Catppuccin-Macchiato-Blue prefer-dark
catppuccin-mocha Catppuccin-Mocha-Standard-Blue-Dark Catppuccin-Mocha-Blue prefer-dark
maui-dark Adwaita-dark Adwaita prefer-dark
maui-light Adwaita Adwaita prefer-light
CASES

test_start "gnome_script_sets_the_shell_theme_only_with_the_extension"
apply_gnome catppuccin-mocha
assert_contains "user-theme name Catppuccin-Mocha" "$(cat "$WORK/calls")" "set when enabled"
apply_gnome catppuccin-mocha other-extension
assert_not_contains "user-theme name" "$(cat "$WORK/calls")" "not set when disabled"
assert_contains "Shell theme not applied" "$(cat "$WORK/out")" "and it says so"

# ── the chezmoi hook ─────────────────────────────────────────────────
CHEZMOI_BIN="$(command -v chezmoi || true)"
if [[ -n "$CHEZMOI_BIN" && "$(uname -s)" == Linux ]]; then
  test_start "chezmoi_hook_builds_the_icons"
  env -i HOME="$WORK/home" PATH="/usr/bin:/bin" "$CHEZMOI_BIN" \
    --config /dev/null --config-format toml --source "$REPO_ROOT" \
    --destination "$WORK/home" --cache "$WORK/cache" \
    --persistent-state "$WORK/state.boltdb" \
    execute-template <"$HOOK" >"$WORK/hook.sh"
  assert_equals 0 $? "the hook renders"
  TRAY_ICON_SOURCE="$SRC" XDG_DATA_HOME="$WORK/data-hook" DOTFILES_SOURCE_DIR="$REPO_ROOT" \
    HOME="$WORK/home" "$BASH_BIN" "$WORK/hook.sh"
  assert_equals 0 $? "the hook runs"
  assert_file_exists "$WORK/data-hook/icons/Adwaita-Tray/scalable/apps/nordvpn-tray-blue.svg" \
    "the hook built the icons"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
