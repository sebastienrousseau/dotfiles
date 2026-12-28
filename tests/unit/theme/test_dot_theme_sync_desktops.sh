#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot-theme-sync on every desktop: which settings each one receives (GNOME,
# KDE, XFCE, wlroots compositors, macOS), and how a desktop is recognised.
# Every desktop command is a stub; see tests/framework/theme_sync_fixture.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/theme_sync_fixture.sh"
trap 'rm -rf "${WORK:?}"' EXIT

# reset_with_walls: a fresh home with the theme family's two wallpapers.
reset_with_walls() {
  fixture_reset
  : >"$H/walls/fix-0.png"
  : >"$H/walls/fix-1.jpg"
}
# assert_call STUB LINE MESSAGE: the stub got exactly these arguments.
assert_call() { assert_contains $'\n'"$2"$'\n' $'\n'"$(calls "$1")"$'\n' "$3"; }

IFACE="set org.gnome.desktop.interface"

test_start "gnome_gets_every_setting_of_the_theme"
reset_with_walls
log_stub gsettings
ts_run XDG_CURRENT_DESKTOP=GNOME -- fix-dark --force
assert_equals 0 "$RC" "the switch succeeds"
assert_call gsettings "$IFACE color-scheme prefer-dark" "colour scheme"
assert_call gsettings "$IFACE gtk-theme Fix-Gtk-Dark" "GTK theme"
assert_call gsettings "$IFACE icon-theme Fix-Icons-Dark" "icon theme"
assert_call gsettings "$IFACE cursor-theme Bibata-Modern-Classic" "cursor theme"
assert_call gsettings "$IFACE monospace-font-name Fix Mono 11" "monospace font"
assert_call gsettings "$IFACE font-name Fix Sans 10" "interface font"
assert_call gsettings "$IFACE document-font-name Fix Serif 12" "document font"
assert_call gsettings "$IFACE accent-color purple" "accent colour"
assert_call gsettings "set org.gnome.shell.extensions.user-theme name Fix-Shell" "Shell theme"
assert_call gsettings "set org.gnome.desktop.background picture-uri file://$H/walls/fix-0.png" "light wallpaper"
assert_call gsettings "set org.gnome.desktop.background picture-uri-dark file://$H/walls/fix-1.jpg" "dark wallpaper"
assert_call gsettings "set org.gnome.desktop.screensaver picture-uri file://$H/walls/fix-1.jpg" "the lock screen follows the mode"
assert_contains "gnome: dark, Fix-Gtk-Dark" "$OUT" "the desktop line names the desktop and theme"

test_start "a_theme_with_a_picture_of_its_own"
fixture_reset
log_stub gsettings
sed "s|^macos_accent = 5|&\\nwallpaper = \"$H/own.jpg\"|" "$THEMES" >"$WORK/themes.new"
cat "$WORK/themes.new" >"$THEMES"
ts_run XDG_CURRENT_DESKTOP=GNOME -- fix-dark --force
assert_equals "" "$(calls gsettings | grep picture-uri)" "one that is not there is not set"
: >"$H/own.jpg"
ts_run XDG_CURRENT_DESKTOP=GNOME -- fix-dark --force
assert_call gsettings "set org.gnome.desktop.background picture-uri-dark file://$H/own.jpg" "one that is there is"

test_start "the_shell_theme_of_the_gtk_theme_is_only_a_fallback"
fixture_reset
log_stub gsettings
mkdir -p "$H/.themes/Fix-Gtk-Dark/gnome-shell" "$H/.themes/Fix-Gtk-Light/gnome-shell"
ts_run XDG_CURRENT_DESKTOP=GNOME -- fix-dark --force
assert_equals "set org.gnome.shell.extensions.user-theme name Fix-Shell" "$(calls gsettings | grep user-theme)" \
  "a theme that names one keeps it"
rm -f "${CALLS:?}/gsettings"
ts_run XDG_CURRENT_DESKTOP=GNOME -- fix-light --force
assert_equals "set org.gnome.shell.extensions.user-theme name Fix-Gtk-Light" "$(calls gsettings | grep user-theme)" \
  "one that names none gets its GTK theme's"

test_start "a_cursor_theme_that_is_not_installed_is_not_set"
fixture_reset
log_stub gsettings
want=""
[[ ! -d /usr/share/icons/Adwaita ]] || want="$IFACE cursor-theme Adwaita"
ts_run XDG_CURRENT_DESKTOP=GNOME DOT_THEME_CURSOR_DARK=No-Such-Cursor -- fix-dark --force
assert_equals "$want" "$(calls gsettings | grep cursor-theme)" "Adwaita where the system has it, else none"

test_start "gnome_reports_when_no_setting_is_accepted"
log_stub gsettings 1
ts_run XDG_CURRENT_DESKTOP=GNOME -- fix-dark --force
assert_equals 0 "$RC" "a refused setting does not fail the switch"
assert_contains "gnome: no changes applied" "$OUT" "the desktop line says so"

test_start "kde_without_plasma_tools_uses_kwriteconfig_and_qdbus"
reset_with_walls
log_stub kwriteconfig6
log_stub qdbus
ts_run XDG_CURRENT_DESKTOP=KDE -- fix-light --force
assert_equals 0 "$RC" "the switch succeeds"
G="--file kdeglobals --group General --key"
assert_call kwriteconfig6 "$G ColorScheme BreezeLight" "colour scheme is written to kdeglobals"
assert_call kwriteconfig6 "$G AccentColor #f6bb00" "accent colour"
assert_call kwriteconfig6 "$G XCursorTheme Bibata-Modern-Ice" "cursor theme"
assert_call kwriteconfig6 "--file kdeglobals --group Icons --key Theme Fix-Icons-Light" "icon theme"
assert_contains "org.kde.PlasmaShell.evaluateScript" "$(calls qdbus)" "the wallpaper goes through the Plasma shell"
assert_contains "d.writeConfig('Image', '$H/walls/fix-0.png')" "$(calls qdbus)" "with the light picture"
assert_call qdbus "org.kde.KWin /KWin reconfigure" "KWin is told to reread its settings"
assert_contains "kde: light, Fix-Gtk-Light" "$OUT" "the desktop line names KDE"

test_start "kde_accent_follows_the_theme_accent"
for pair in "-1 #4d4d4d" "0 #da4453" "1 #f67400" "3 #2ecc71" "4 #3daee9" "5 #9b59b6" "6 #e91e63"; do
  fixture_reset
  log_stub kwriteconfig6
  set_accent "${pair% *}"
  ts_run XDG_CURRENT_DESKTOP=KDE -- fix-dark --force
  assert_call kwriteconfig6 "$G AccentColor ${pair#* }" "accent ${pair% *} is ${pair#* }"
done

test_start "xfce_gets_theme_fonts_cursor_and_every_monitor_wallpaper"
reset_with_walls
stub xfconf-query <<'STUB'
printf '%s\n' "$*" >>"$CALLS/xfconf-query"
[[ "$*" != "-c xfce4-desktop -l" ]] ||
  printf '%s\n' /backdrop/screen0/monitor0/last-image /backdrop/screen0/style /backdrop/screen0/monitor1/last-image
STUB
ts_run XDG_CURRENT_DESKTOP=XFCE -- fix-dark --force
assert_equals 0 "$RC" "the switch succeeds"
X="-c xsettings -p"
assert_call xfconf-query "$X /Net/ThemeName -s Fix-Gtk-Dark" "GTK theme"
assert_call xfconf-query "$X /Net/IconThemeName -s Fix-Icons-Dark" "icon theme"
assert_call xfconf-query "$X /Gtk/CursorThemeName -s Bibata-Modern-Classic" "cursor theme"
assert_call xfconf-query "$X /Gtk/FontName -s Fix Sans 10" "interface font"
assert_call xfconf-query "$X /Gtk/MonospaceFontName -s Fix Mono 11" "monospace font"
assert_call xfconf-query "$X /Gtk/PreferDarkTheme -s true -n -t bool" "dark preference"
assert_call xfconf-query "-c xfce4-desktop -p /backdrop/screen0/monitor0/last-image -s $H/walls/fix-1.jpg" "first monitor"
assert_call xfconf-query "-c xfce4-desktop -p /backdrop/screen0/monitor1/last-image -s $H/walls/fix-1.jpg" "second monitor"
assert_not_contains "/backdrop/screen0/style -s" "$(calls xfconf-query)" "other desktop properties stay as they are"
assert_contains "xfce: dark, Fix-Gtk-Dark" "$OUT" "the desktop line names XFCE"

test_start "a_desktop_without_its_settings_tool_still_switches_the_rest"
for de in XFCE GNOME; do
  for sequential in 0 1; do
    reset_with_walls
    rm -f "${WORK:?}/stubs/xfconf-query" "${WORK:?}/stubs/gsettings"
    ts_run XDG_CURRENT_DESKTOP=$de DOT_THEME_SEQUENTIAL=$sequential -- fix-light --force
    assert_equals "0 fix-light fix light light" "$RC $(ts_active)" "$de, sequential=$sequential: the theme is active"
    assert_contains "no changes applied" "$OUT" "and the desktop step is reported"
  done
done

test_start "kde_without_kwriteconfig_still_switches"
reset_with_walls
rm -f "${WORK:?}"/stubs/kwriteconfig*
log_stub plasma-apply-colorscheme
ts_run XDG_CURRENT_DESKTOP=KDE DOT_THEME_SEQUENTIAL=1 -- fix-light --force
assert_equals "0 fix-light fix light light" "$RC $(ts_active)" "the theme is active"
assert_equals "BreezeLight" "$(calls plasma-apply-colorscheme)" "Plasma's own tool sets the scheme"

test_start "kde_without_any_of_its_tools_changed_nothing"
reset_with_walls
ts_run XDG_CURRENT_DESKTOP=KDE -- fix-light --force
assert_equals 0 "$RC" "the switch succeeds"
assert_contains "kde: no changes applied" "$OUT" "the wallpaper is not said to be set"

test_start "dms_settings_count_as_a_desktop_change"
fixture_reset
stub dms <<<'exit 0'
mkdir -p "$H/.config/DankMaterialShell"
echo '{"currentThemeName": "blue"}' >"$H/.config/DankMaterialShell/settings.json"
ts_run XDG_CURRENT_DESKTOP=niri -- fix-light --force
assert_file_contains "$H/.config/DankMaterialShell/settings.json" '"currentThemeName": "dynamic"' "its colours follow the wallpaper"
assert_contains "niri: light, Fix-Gtk-Light" "$OUT" "and the desktop is reported as switched"

test_start "sway_sets_the_wallpaper_with_a_running_swww"
reset_with_walls
log_stub gsettings
log_stub swww
ts_run XDG_CURRENT_DESKTOP=sway FAKE_PROCS="swww-daemon 1" -- fix-light --force
assert_call swww "img $H/walls/fix-0.png --transition-type fade --transition-duration 1" "swww shows the light picture"
assert_call gsettings "$IFACE color-scheme prefer-light" "GTK apps get the light scheme"
assert_call gsettings "$IFACE accent-color yellow" "and the accent"
assert_contains "sway: light, Fix-Gtk-Light" "$OUT" "the desktop line names sway"

test_start "hyprland_sets_the_wallpaper_with_hyprpaper"
reset_with_walls
log_stub hyprctl
ts_run XDG_CURRENT_DESKTOP=Hyprland FAKE_PROCS="Hyprland 1" -- fix-dark --force
assert_equals "hyprpaper preload $H/walls/fix-1.jpg
hyprpaper wallpaper ,$H/walls/fix-1.jpg" "$(calls hyprctl)" "the picture is loaded, then shown"
assert_contains "hyprland: dark, Fix-Gtk-Dark" "$OUT" "the desktop line names Hyprland"

test_start "hyprctl_is_not_asked_where_hyprland_does_not_run"
reset_with_walls
log_stub hyprctl
ts_run XDG_CURRENT_DESKTOP=sway -- fix-dark --force
assert_equals "" "$(calls hyprctl)" "it is installed, but another compositor runs"
assert_contains "sway: no changes applied" "$OUT" "and no picture is said to be shown"

# With no XDG_CURRENT_DESKTOP (a plain ssh or tty session), the running
# shell process says which desktop it is.
test_start "a_desktop_is_recognised_by_its_running_process"
fixture_reset
for cmd in gsettings xfconf-query kwriteconfig6; do log_stub "$cmd"; done
for pair in "plasmashell kde" "gnome-shell gnome" "xfce4-session xfce" "cinnamon cinnamon" \
  "mate-session mate" "sway sway" "Hyprland hyprland" "niri niri" "bash unknown"; do
  ts_run FAKE_PROCS="${pair% *} 1" -- fix-dark --force
  assert_contains "${pair#* }: dark, Fix-Gtk-Dark" "$OUT" "${pair% *} means ${pair#* }"
done
ts_run XDG_CURRENT_DESKTOP=Unity:Unity7:ubuntu -- fix-dark --force
assert_contains "unity: dark, Fix-Gtk-Dark" "$OUT" "Unity is recognised by its name"

test_start "the_dry_run_names_the_desktop_the_switch_would_use"
fixture_reset
for de in sway niri Hyprland MATE LXQt Unity KDE XFCE GNOME; do
  ts_run XDG_CURRENT_DESKTOP=$de -- fix-light --dry-run
  assert_contains "detected DE: $(printf '%s' "$de" | tr '[:upper:]' '[:lower:]')" "$OUT" "$de"
done

test_start "macos_highlight_colour_follows_the_theme_accent"
for pair in "0 Red" "1 Orange" "3 Green" "4 Blue" "5 Purple" "6 Pink" "9 Blue"; do
  fixture_reset
  for cmd in osascript defaults killall; do log_stub "$cmd"; done
  set_accent "${pair% *}"
  ts_run FAKE_OS=Darwin -- fix-dark --force
  assert_call defaults "write -g AppleAccentColor -int ${pair% *}" "accent ${pair% *} is written"
  assert_contains " ${pair#* }"$'\n' "$(calls defaults | grep AppleHighlightColor)"$'\n' "with the ${pair#* } highlight"
done
assert_call killall "-HUP cfprefsd" "running apps are told to reread the preferences"

test_start "macos_reports_when_the_appearance_cannot_be_set"
fixture_reset
for cmd in osascript defaults killall; do log_stub "$cmd" 1; done
ts_run FAKE_OS=Darwin -- fix-dark --force
assert_equals 0 "$RC" "the theme switch itself still succeeds"
assert_contains "macOS appearance unchanged" "$OUT" "the desktop line says so"
assert_equals "" "$(calls killall)" "nothing is restarted for no change"

ts_results
