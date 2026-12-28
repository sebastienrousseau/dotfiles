#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# install-catppuccin-themes.sh and apply-gnome-theme.sh in a sandbox HOME.
# git creates the repositories it is asked to clone; gsettings, dconf, sudo
# and the GNOME commands are stubs that log their arguments.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

INSTALL="$REPO_ROOT/scripts/theme/install-catppuccin-themes.sh"
APPLY="$REPO_ROOT/scripts/theme/apply-gnome-theme.sh"
REAL_BASH="$(command -v bash)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-catppuccin.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
SYS="$(host_path_without "$WORK/sys" git curl sudo shuf gsettings dconf gnome-tweaks \
  gnome-extensions gnome-shell busctl gtk-update-icon-cache)"
H="$WORK/home"
CALLS="$WORK/calls"

# stub NAME BODY: a command that logs its arguments, then runs BODY.
stub() {
  printf '#!%s\necho "%s $*" >>"%s"\n%s\n' "$REAL_BASH" "$1" "$CALLS" "$2" >"$WORK/stubs/$1"
  chmod +x "${WORK:?}/stubs/$1"
}
# reset: an empty home, and the commands every run needs.
reset() {
  rm -rf "${WORK:?}/home" "${WORK:?}/stubs" "${WORK:?}/calls"
  mkdir -p "$H/.config" "$H/walls" "$WORK/stubs"
  : >"$CALLS"
  stub sudo 'exit 1'
  stub curl ':'
  # shellcheck disable=SC2016 # the stub's own arguments
  stub git 'repo="${3:-$(basename "$2" .git)}"
mkdir -p "$repo/themes" "$repo/cursors" "$repo/os" "$repo/misc"
cd "$repo" || exit 1
case "$repo" in
  catppuccin-gtk) mkdir -p themes/Catppuccin-{Latte-Standard-Blue-Light,Mocha-Standard-Blue-Dark} ;;
  papirus-icon-theme) for t in Papirus Papirus-Dark; do mkdir "$t"; : >"$t/index.theme"; done ;;
  catppuccin-gnome-shell) mkdir -p themes/Catppuccin-Mocha ;;
  catppuccin-cursors) mkdir -p Catppuccin-Mocha-Blue cursors/Catppuccin-Mocha-Blue ;;
  catppuccin-wallpapers) echo mocha >os/cat-mocha.png; echo none >misc/other.png ;;
esac'
}
# run SCRIPT ARG...: with the stubs and the system tools only.
run() {
  RC=0
  OUT="$(cd "$WORK" && HOME="$H" PATH="$WORK/stubs:$SYS" XDG_CURRENT_DESKTOP="${DESKTOP-GNOME}" \
    DOTFILES_WALLPAPER_DIR="$H/walls" "$REAL_BASH" "$@" </dev/null 2>&1)" || RC=$?
}
# on_a_terminal SCRIPT ARG...: the same with a pseudo-terminal as stdout.
on_a_terminal() {
  OUT="$(HOME="$H" PATH="$WORK/stubs:$SYS" XDG_CURRENT_DESKTOP=GNOME "$PY" -c '
import pty, sys
pty.spawn(sys.argv[1:])' "$REAL_BASH" "$@" </dev/null 2>&1)" || true
}
PY="$(python3 -c 'import sys; print(sys.executable)')"
calls() { grep "^$1 " "$CALLS" || true; }
GREEN_ON=$'\033[0;32m'

# ---------------------------------------------------------------------------
# install-catppuccin-themes.sh
# ---------------------------------------------------------------------------
test_start "install_needs_git"
reset
rm "${WORK:?}/stubs/git"
run "$INSTALL" gtk
assert_equals 1 "$RC" "exit status"
assert_contains "git is required but not installed." "$OUT" "the missing tool is named"

test_start "install_names_a_missing_dependency"
reset
rm "${WORK:?}/stubs/curl"
run "$INSTALL"
assert_equals 1 "$RC" "exit status"
assert_contains "Missing required dependencies: curl" "$OUT" "the missing tool is named"
assert_contains "Optional dependency missing: gnome-tweaks" "$OUT" "and an optional one"
assert_equals "" "$(calls git)" "nothing is downloaded"

test_start "install_everything_puts_each_part_in_place"
reset
run "$INSTALL" install
assert_equals 0 "$RC" "exit status"
for d in .themes/Catppuccin-Latte-Standard-Blue-Light .themes/Catppuccin-Mocha-Standard-Blue-Dark \
  .themes/Catppuccin-Mocha .icons/Papirus-Dark; do
  assert_dir_exists "$H/$d" "$d"
done
assert_equals "mocha" "$(cat "$H/.local/share/backgrounds/catppuccin/cat_mocha.png")" "the wallpaper, by its flavour"
assert_contains "Theme Catppuccin-Frappe-Standard-Blue-Dark not found in repository" "$OUT" "a part the repository lacks is named"
assert_contains "Wallpapers: $H/.local/share/backgrounds/catppuccin" "$OUT" "the summary says where they are"
assert_contains "Catppuccin theme installation completed!" "$OUT" "and the end is reached"

test_start "install_gtk_and_icons_refresh_the_icon_cache"
reset
stub gtk-update-icon-cache ':'
stub gnome-shell ':'
stub busctl ':'
run "$INSTALL" icons
assert_equals 0 "$RC" "exit status"
assert_equals "gtk-update-icon-cache -f $H/.icons/Papirus
gtk-update-icon-cache -f $H/.icons/Papirus-Dark" "$(calls gtk-update-icon-cache)" "each installed icon theme"
assert_contains "org.gnome.Shell Eval" "$(calls busctl)" "a running GNOME Shell is asked to reload"
run "$INSTALL" gtk
assert_equals 0 "$RC" "gtk: exit status"
assert_dir_exists "$H/.themes/Catppuccin-Mocha-Standard-Blue-Dark" "gtk: the theme is installed"

test_start "install_cursors_only"
reset
run "$INSTALL" cursors
assert_equals 0 "$RC" "exit status"
assert_dir_exists "$H/.icons/Catppuccin-Mocha-Blue" "the cursor theme is installed"
assert_dir_not_exists "$H/.themes/Catppuccin-Mocha" "and nothing else"

test_start "install_cursors_from_either_folder_of_the_repository"
for layout in . cursors; do
  reset
  stub git "mkdir -p \"\$3/$layout/Catppuccin-Mocha-Blue\""
  run "$INSTALL" cursors
  assert_equals 0 "$RC" "$layout: exit status"
  assert_dir_exists "$H/.icons/Catppuccin-Mocha-Blue" "$layout: the cursor theme is installed"
done

# What catppuccin/cursors holds today: sources, no built theme.
test_start "install_cursors_says_when_the_repository_has_none"
reset
# shellcheck disable=SC2016 # the stub's own argument
stub git 'mkdir -p "$3/src/svgs"'
run "$INSTALL" cursors
assert_equals 0 "$RC" "exit status"
assert_contains "https://github.com/catppuccin/cursors/releases" "$OUT" "it says where built themes are"
assert_equals "" "$(ls "$H/.icons")" "nothing is installed"

test_start "install_refresh_downloads_nothing"
reset
run "$INSTALL" refresh
assert_equals 0 "$RC" "exit status"
assert_contains "GTK theme cache refreshed" "$OUT" "it reports the refresh"
assert_equals "" "$(calls git)" "no repository is cloned"
RC=0
OUT="$(env -u XDG_CURRENT_DESKTOP HOME="$H" PATH="$WORK/stubs:$SYS" "$REAL_BASH" "$INSTALL" refresh </dev/null 2>&1)" || RC=$?
assert_equals 0 "$RC" "and works outside a desktop session"

test_start "install_wallpapers_system_wide_with_sudo"
if [[ -w /usr/share/backgrounds/catppuccin ]]; then
  printf '  · skipped: this user can write the system wallpaper folder\n'
else
  reset
  stub sudo ':'
  run "$INSTALL" wallpapers
  assert_equals 0 "$RC" "exit status"
  assert_contains "sudo mkdir -p /usr/share/backgrounds/catppuccin" "$(calls sudo)" "the folder is made as root"
  assert_contains "sudo cp os/cat-mocha.png /usr/share/backgrounds/catppuccin/cat_mocha.png" "$(calls sudo)" "and filled as root"
fi

test_start "install_help_and_unknown_options"
reset
run "$INSTALL" help
assert_equals 0 "$RC" "help: exit status"
assert_contains "wallpapers  Install only wallpapers" "$OUT" "help lists the parts"
run "$INSTALL" sounds
assert_equals 1 "$RC" "unknown: exit status"
assert_contains "Unknown option: sounds" "$OUT" "unknown: the option is named"

test_start "install_colours_a_terminal_only"
on_a_terminal "$INSTALL" refresh
assert_contains "${GREEN_ON}[SUCCESS]" "$OUT" "colours on a terminal"
run "$INSTALL" refresh
assert_not_contains "$GREEN_ON" "$OUT" "none in a pipe"

# ---------------------------------------------------------------------------
# apply-gnome-theme.sh
# ---------------------------------------------------------------------------
# reset_gnome: a home with the Catppuccin themes and a logging gsettings.
reset_gnome() {
  reset
  mkdir -p "$H/.themes/Catppuccin-Mocha"
  stub dconf 'echo "[/]"'
  # shellcheck disable=SC2016
  stub gsettings 'case "$1" in list-keys) echo color-scheme ;; get) echo "value of $3" ;; esac'
}
BG="gsettings set org.gnome.desktop.background"
LOCK="gsettings set org.gnome.desktop.screensaver picture-uri"

test_start "apply_needs_a_theme_name_and_gsettings"
reset_gnome
run "$APPLY"
assert_equals 1 "$RC" "no name: exit status"
assert_contains "Usage: $APPLY <theme-name>" "$OUT" "no name: usage"
rm "${WORK:?}/stubs/gsettings"
DESKTOP=KDE run "$APPLY" maui-dark
assert_equals 1 "$RC" "no gsettings: exit status"
assert_contains "gsettings command not found" "$OUT" "no gsettings: it is named"
assert_contains "Not running GNOME desktop" "$OUT" "another desktop is pointed out"

test_start "apply_current_shows_the_settings"
reset_gnome
run "$APPLY" current
assert_equals 0 "$RC" "exit status"
assert_contains "GTK Theme: value of gtk-theme" "$OUT" "GTK theme"
assert_contains "Shell Theme: value of name" "$OUT" "Shell theme"
assert_contains "Color Scheme: value of color-scheme" "$OUT" "colour scheme"
assert_not_contains "gsettings set" "$(calls gsettings)" "nothing is changed"

test_start "apply_backup_saves_the_settings"
run "$APPLY" backup
assert_equals 0 "$RC" "exit status"
assert_equals "3" "$(cat "$H/.config/"gnome-theme-backup-*.dconf.* | grep -c '^\[/\]$')" "interface, windows and shell"
rm -r "${WORK:?}/home/.config"
run "$APPLY" backup
assert_equals 0 "$RC" "a backup that cannot be written is not fatal"
assert_contains "Could not create backup" "$OUT" "but is reported"

test_start "apply_sets_a_wallpaper_pair_and_the_lock_screen_by_mode"
reset_gnome
: >"$H/walls/sea-light.jpg"
: >"$H/walls/sea-dark.jpg"
run "$APPLY" catppuccin-mocha
assert_equals 0 "$RC" "exit status"
assert_contains "$BG picture-uri file://$H/walls/sea-light.jpg" "$(cat "$CALLS")" "light picture"
assert_contains "$BG picture-uri-dark file://$H/walls/sea-dark.jpg" "$(cat "$CALLS")" "dark picture"
assert_equals "$LOCK file://$H/walls/sea-dark.jpg" "$(grep screensaver "$CALLS")" "the lock screen is dark with a dark theme"
stub shuf 'head -1'
: >"$CALLS"
run "$APPLY" catppuccin-latte
assert_equals "$LOCK file://$H/walls/sea-light.jpg" "$(grep screensaver "$CALLS")" "and light with a light one"
assert_equals "shuf -n 1" "$(calls shuf)" "a random picture is taken where shuf exists"

test_start "apply_uses_the_installed_catppuccin_wallpaper"
reset_gnome
CAT="$H/.local/share/backgrounds/catppuccin"
mkdir -p "$CAT"
: >"$CAT/cat_mocha.png"
run "$APPLY" catppuccin-mocha
[[ ! -f /usr/share/backgrounds/catppuccin/cat_mocha.png ]] || CAT=/usr/share/backgrounds/catppuccin
assert_equals "$LOCK file://$CAT/cat_mocha.png" "$(grep screensaver "$CALLS")" "one picture for the lock screen"
assert_contains "$BG picture-uri-dark file://$CAT/cat_mocha.png" "$(cat "$CALLS")" "and for both modes"

test_start "apply_tries_the_shell_theme_without_gnome_extensions"
stub gsettings '[[ "$*" != *user-theme* ]]'
run "$APPLY" catppuccin-mocha
assert_equals 0 "$RC" "a refused shell theme is not fatal"
assert_contains "user-theme name Catppuccin-Mocha" "$(calls gsettings)" "it is tried"
assert_contains "Could not set shell theme" "$OUT" "and the refusal is reported"

test_start "apply_installs_the_themes_when_they_are_missing"
reset_gnome
rm -r "${WORK:?}/home/.themes"
run "$APPLY" catppuccin-mocha
assert_contains "Catppuccin themes not found. Installing them first" "$OUT" "it says so"
assert_dir_exists "$H/.themes/Catppuccin-Mocha-Standard-Blue-Dark" "and installs them"
assert_equals 0 "$RC" "exit status"
assert_contains "set org.gnome.desktop.interface gtk-theme Catppuccin-Mocha" "$(calls gsettings)" "then the theme is applied"

test_start "apply_colours_a_terminal_only"
reset_gnome
on_a_terminal "$APPLY" backup
assert_contains "${GREEN_ON}[SUCCESS]" "$OUT" "colours on a terminal"
run "$APPLY" backup
assert_not_contains "$GREEN_ON" "$OUT" "none in a pipe"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
