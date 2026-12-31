#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What dot-theme-sync's reload_desktop asks of each desktop environment:
# every gsettings, kwriteconfig, xfconf-query, wallpaper and compositor call,
# in order, plus the summary it leaves. Runs the function in a sandbox whose
# PATH holds only the named recording stubs and core utilities.
# shellcheck disable=SC1090,SC1091

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/theme-desktop-traces.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
REAL_BASH="${BASH:-$(command -v bash)}"
CALLS="$WORK/calls"
TOOLS="$WORK/tools"
SBOX_HOME="$WORK/home"
SRC="$WORK/src"
mkdir -p "$TOOLS" "$SRC/.theme-manifest" "$SBOX_HOME/Pictures/Wallpapers" \
  "$SBOX_HOME/.icons/ice" "$SBOX_HOME/.icons/classic" "$SBOX_HOME/.themes/Full-gtk/gnome-shell"
: >"$SRC/.chezmoidata.toml"
: >"$SBOX_HOME/Pictures/Wallpapers/full-0.png"
: >"$SBOX_HOME/Pictures/Wallpapers/full-1.jpg"

for t in awk sed grep head tr cat date dirname; do
  ln -s "$(command -v "$t")" "$TOOLS/$t"
done
printf '#!%s\necho Linux\n' "$REAL_BASH" >"$TOOLS/uname"
chmod +x "$TOOLS/uname"

cat >"$SRC/.theme-manifest/themes.toml" <<'TOML'
[themes.full-dark]
mode = "dark"
family = "full"
macos_accent = 5

[themes.full-dark.app]
gtk_theme = "Full-gtk"
gtk_icon = "Full-icons"
mono_font = "Mono 11"
ui_font = "Sans 10"
document_font = "Serif 10"

[themes.full-light]
mode = "light"
family = "full"
macos_accent = 2

[themes.full-light.app]
gtk_theme = "Full-gtk-light"

[themes.bare-dark]
mode = "dark"
family = "bare"
TOML

# The coverage runner's tracing, when it is on: env -i would drop it.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done

# desktop <theme> <XDG_CURRENT_DESKTOP> <stub>...: reload_desktop's calls and
# summary, with the sandbox paths shortened. RUNNING names the processes
# pgrep finds; FAILING the stubs that exit 1.
RUNNING=""
FAILING=""
desktop() {
  local theme="$1" session="$2" stub stubs
  shift 2
  stubs="$(mktemp -d "$WORK/stubs.XXXXXX")"
  : >"$CALLS"
  # shellcheck disable=SC2016 # the stub expands RUNNING, not this script
  printf '#!%s\n[[ " $RUNNING " == *" $2 "* ]]\n' "$REAL_BASH" >"$stubs/pgrep"
  chmod +x "$stubs/pgrep"
  for stub in "$@"; do
    cat >"$stubs/$stub" <<EOF
#!$REAL_BASH
printf '%s %s\n' "$stub" "\$*" >>"\$CALLS"
[[ "$stub \$*" == "xfconf-query -c xfce4-desktop -l" ]] &&
  printf '%s\n' /backdrop/screen0/monitor0/last-image /backdrop/other /backdrop/screen0/monitor1/last-image
[[ " \$FAILING " != *" $stub "* ]]
EOF
    chmod +x "$stubs/$stub"
  done
  {
    # shellcheck disable=SC2016 # expanded by the sandboxed shell
    env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$SBOX_HOME" PATH="$stubs:$TOOLS" LANG=C LC_ALL=C TERM=dumb \
      CHEZMOI_SOURCE_DIR="$SRC" XDG_CURRENT_DESKTOP="$session" CALLS="$CALLS" \
      RUNNING="$RUNNING" FAILING="$FAILING" \
      DOT_THEME_CURSOR_LIGHT=ice DOT_THEME_CURSOR_DARK=classic \
      "$REAL_BASH" -c 'source "$1"; reload_desktop "$2"
        echo "reloaded=${RELOADED[*]:-} skipped=${SKIPPED[*]:-}"' _ \
      "$REPO_ROOT/plugins/theme/libexec/dot-theme-sync" "$theme" 2>&1
    echo "exit=$?"
    cat "$CALLS"
  } | sed -e "s|$SBOX_HOME|~|g" -e 's/ *$//'
}

# trace <description>: compare $got with the expected trace on stdin.
trace() {
  assert_equals "$(cat)" "$got" "$1"
}

test_start "gnome_gets_every_setting_of_a_full_theme"
RUNNING=""
FAILING=""
got="$(desktop full-dark ubuntu:GNOME gsettings)"
trace "GNOME: scheme, themes, fonts, wallpapers and accent" <<'EOF'
  ✓  Desktop      gnome: dark, Full-gtk
reloaded=desktop skipped=
exit=0
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk
gsettings set org.gnome.desktop.interface icon-theme Full-icons
gsettings set org.gnome.desktop.interface cursor-theme classic
gsettings set org.gnome.desktop.interface monospace-font-name Mono 11
gsettings set org.gnome.desktop.interface font-name Sans 10
gsettings set org.gnome.desktop.interface document-font-name Serif 10
gsettings set org.gnome.shell.extensions.user-theme name Full-gtk
gsettings set org.gnome.desktop.background picture-uri file://~/Pictures/Wallpapers/full-0.png
gsettings set org.gnome.desktop.background picture-uri-dark file://~/Pictures/Wallpapers/full-1.jpg
gsettings set org.gnome.desktop.screensaver picture-uri file://~/Pictures/Wallpapers/full-1.jpg
gsettings set org.gnome.desktop.interface accent-color purple
EOF

test_start "gnome_light_theme_skips_what_it_does_not_name"
RUNNING=""
FAILING=""
got="$(desktop full-light GNOME gsettings)"
trace "GNOME: only the values the theme has" <<'EOF'
  ✓  Desktop      gnome: light, Full-gtk-light
reloaded=desktop skipped=
exit=0
gsettings set org.gnome.desktop.interface color-scheme prefer-light
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk-light
gsettings set org.gnome.desktop.interface cursor-theme ice
gsettings set org.gnome.desktop.background picture-uri file://~/Pictures/Wallpapers/full-0.png
gsettings set org.gnome.desktop.background picture-uri-dark file://~/Pictures/Wallpapers/full-1.jpg
gsettings set org.gnome.desktop.screensaver picture-uri file://~/Pictures/Wallpapers/full-0.png
gsettings set org.gnome.desktop.interface accent-color yellow
EOF

test_start "gnome_bare_theme_sets_scheme_and_cursor"
RUNNING=""
FAILING=""
got="$(desktop bare-dark GNOME gsettings)"
trace "GNOME: no wallpaper, font or accent to set" <<'EOF'
  ✓  Desktop      gnome: dark, default
reloaded=desktop skipped=
exit=0
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
gsettings set org.gnome.desktop.interface cursor-theme classic
EOF

test_start "gnome_reports_no_change_when_gsettings_refuses"
RUNNING=""
FAILING="gsettings"
got="$(desktop full-dark GNOME gsettings)"
trace "GNOME: every key is tried, none counted" <<'EOF'
  ·  Desktop      gnome: no changes applied
reloaded= skipped=desktop
exit=0
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk
gsettings set org.gnome.desktop.interface icon-theme Full-icons
gsettings set org.gnome.desktop.interface cursor-theme classic
gsettings set org.gnome.desktop.interface monospace-font-name Mono 11
gsettings set org.gnome.desktop.interface font-name Sans 10
gsettings set org.gnome.desktop.interface document-font-name Serif 10
gsettings set org.gnome.shell.extensions.user-theme name Full-gtk
gsettings set org.gnome.desktop.background picture-uri file://~/Pictures/Wallpapers/full-0.png
gsettings set org.gnome.desktop.background picture-uri-dark file://~/Pictures/Wallpapers/full-1.jpg
gsettings set org.gnome.desktop.screensaver picture-uri file://~/Pictures/Wallpapers/full-1.jpg
gsettings set org.gnome.desktop.interface accent-color purple
EOF

test_start "kde_prefers_the_plasma_tools"
RUNNING=""
FAILING=""
got="$(desktop full-dark KDE plasma-apply-colorscheme kwriteconfig6 kwriteconfig5 gsettings plasma-apply-wallpaperimage qdbus)"
trace "KDE: plasma-apply-*, kwriteconfig6 and GTK keys" <<'EOF'
  ✓  Desktop      kde: dark, Full-gtk
reloaded=desktop skipped=
exit=0
plasma-apply-colorscheme BreezeDark
kwriteconfig6 --file kdeglobals --group General --key AccentColor #9b59b6
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk
gsettings set org.gnome.desktop.interface icon-theme Full-icons
kwriteconfig6 --file kdeglobals --group Icons --key Theme Full-icons
kwriteconfig6 --file kdeglobals --group General --key XCursorTheme classic
gsettings set org.gnome.desktop.interface cursor-theme classic
kwriteconfig6 --file kdeglobals --group General --key font Sans 10
kwriteconfig6 --file kdeglobals --group General --key fixed Mono 11
gsettings set org.gnome.desktop.interface monospace-font-name Mono 11
gsettings set org.gnome.desktop.interface font-name Sans 10
plasma-apply-wallpaperimage ~/Pictures/Wallpapers/full-1.jpg
qdbus org.kde.KWin /KWin reconfigure
EOF

test_start "lxqt_falls_back_to_kwriteconfig5_and_qdbus"
RUNNING=""
FAILING=""
got="$(desktop full-light LXQt kwriteconfig5 qdbus)"
trace "LXQt: kwriteconfig5 and the plasmashell script" <<'EOF'
  ✓  Desktop      lxqt: light, Full-gtk-light
reloaded=desktop skipped=
exit=0
kwriteconfig5 --file kdeglobals --group General --key ColorScheme BreezeLight
kwriteconfig5 --file kdeglobals --group General --key AccentColor #f6bb00
kwriteconfig5 --file kdeglobals --group General --key XCursorTheme ice
qdbus org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript
        var Desktops = desktops();
        for (i=0; i<Desktops.length; i++) {
          d = Desktops[i];
          d.wallpaperPlugin = 'org.kde.image';
          d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General'];
          d.writeConfig('Image', '~/Pictures/Wallpapers/full-0.png');
        }
qdbus org.kde.KWin /KWin reconfigure
EOF

test_start "kde_without_kwriteconfig_still_sets_the_gtk_keys"
RUNNING=""
FAILING=""
got="$(desktop full-dark KDE gsettings)"
trace "KDE: a missing kwriteconfig is not fatal" <<'EOF'
  ✓  Desktop      kde: dark, Full-gtk
reloaded=desktop skipped=
exit=0
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk
gsettings set org.gnome.desktop.interface icon-theme Full-icons
gsettings set org.gnome.desktop.interface cursor-theme classic
gsettings set org.gnome.desktop.interface monospace-font-name Mono 11
gsettings set org.gnome.desktop.interface font-name Sans 10
EOF

test_start "xfce_sets_xsettings_and_every_monitor"
RUNNING=""
FAILING=""
got="$(desktop full-dark XFCE xfconf-query)"
trace "XFCE: xsettings and each last-image property" <<'EOF'
  ✓  Desktop      xfce: dark, Full-gtk
reloaded=desktop skipped=
exit=0
xfconf-query -c xsettings -p /Net/ThemeName -s Full-gtk
xfconf-query -c xsettings -p /Net/IconThemeName -s Full-icons
xfconf-query -c xsettings -p /Gtk/CursorThemeName -s classic
xfconf-query -c xsettings -p /Gtk/FontName -s Sans 10
xfconf-query -c xsettings -p /Gtk/MonospaceFontName -s Mono 11
xfconf-query -c xsettings -p /Gtk/PreferDarkTheme -s true -n -t bool
xfconf-query -c xfce4-desktop -l
xfconf-query -c xfce4-desktop -p /backdrop/screen0/monitor0/last-image -s ~/Pictures/Wallpapers/full-1.jpg
xfconf-query -c xfce4-desktop -p /backdrop/screen0/monitor1/last-image -s ~/Pictures/Wallpapers/full-1.jpg
EOF

test_start "xfce_bare_theme_sets_cursor_and_hint"
RUNNING=""
FAILING=""
got="$(desktop bare-dark XFCE xfconf-query)"
trace "XFCE: nothing else to set" <<'EOF'
  ✓  Desktop      xfce: dark, default
reloaded=desktop skipped=
exit=0
xfconf-query -c xsettings -p /Gtk/CursorThemeName -s classic
xfconf-query -c xsettings -p /Gtk/PreferDarkTheme -s true -n -t bool
EOF

test_start "xfce_without_xfconf_is_skipped_not_fatal"
RUNNING=""
FAILING=""
got="$(desktop full-dark XFCE)"
trace "XFCE: the missing tool leaves a skip" <<'EOF'
  ·  Desktop      xfce: no changes applied
reloaded= skipped=desktop
exit=0
EOF

test_start "sway_uses_gsettings_and_swww"
RUNNING="swww-daemon"
FAILING=""
got="$(desktop full-dark sway gsettings swww hyprctl)"
trace "sway: swww draws the wallpaper" <<'EOF'
  ✓  Desktop      sway: dark, Full-gtk
reloaded=desktop skipped=
exit=0
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk
gsettings set org.gnome.desktop.interface icon-theme Full-icons
gsettings set org.gnome.desktop.interface cursor-theme classic
gsettings set org.gnome.desktop.interface monospace-font-name Mono 11
gsettings set org.gnome.desktop.interface font-name Sans 10
gsettings set org.gnome.desktop.interface accent-color purple
swww img ~/Pictures/Wallpapers/full-1.jpg --transition-type fade --transition-duration 1
EOF

test_start "hyprland_found_by_process_uses_hyprpaper"
RUNNING="Hyprland"
FAILING=""
got="$(desktop full-light '' gsettings swww hyprctl)"
trace "Hyprland: found by its process, hyprctl draws" <<'EOF'
  ✓  Desktop      hyprland: light, Full-gtk-light
reloaded=desktop skipped=
exit=0
gsettings set org.gnome.desktop.interface color-scheme prefer-light
gsettings set org.gnome.desktop.interface gtk-theme Full-gtk-light
gsettings set org.gnome.desktop.interface cursor-theme ice
gsettings set org.gnome.desktop.interface accent-color yellow
hyprctl hyprpaper preload ~/Pictures/Wallpapers/full-0.png
hyprctl hyprpaper wallpaper ,~/Pictures/Wallpapers/full-0.png
EOF

test_start "niri_without_its_tools_reports_no_change"
RUNNING=""
FAILING=""
got="$(desktop full-dark niri swww)"
trace "niri: no gsettings and no swww daemon" <<'EOF'
  ·  Desktop      niri: no changes applied
reloaded= skipped=desktop
exit=0
EOF

test_start "unknown_desktop_without_gsettings_is_skipped_not_fatal"
RUNNING=""
FAILING=""
got="$(desktop full-dark '')"
trace "unknown desktop: the missing tool leaves a skip" <<'EOF'
  ·  Desktop      unknown: no changes applied
reloaded= skipped=desktop
exit=0
EOF

printf "RESULTS:%d:%d:%d\n" "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
