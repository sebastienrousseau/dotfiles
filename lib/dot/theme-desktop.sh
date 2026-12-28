#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The desktop targets of dot-theme-sync, which sources this file: reads what a
# theme looks like (wallpaper frames, fonts, cursor, shell theme, accent),
# finds the running Linux desktop environment and applies it there. Uses
# THEMES_FILE, RELOADED, SKIPPED and the output helpers from dot-theme-sync;
# macOS is in theme-macos.sh.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# Load all fields we need from [themes.<theme>] and [themes.<theme>.app] in a
# single awk pass and populate globals. themes.toml is ~285 KB; the previous
# code scanned it once per key (~6 scans per theme switch). This is one scan.
# Sets: TH_MODE, TH_FAMILY, TH_WALLPAPER, TH_MACOS_ACCENT,
#       TH_GTK_THEME, TH_GTK_ICON, TH_GNOME_SHELL
_load_theme_fields() {
  local theme="$1"
  TH_MODE=""
  TH_FAMILY=""
  TH_WALLPAPER=""
  TH_MACOS_ACCENT=""
  TH_GTK_THEME=""
  TH_GTK_ICON=""
  TH_GNOME_SHELL=""
  TH_MONO_FONT=""
  TH_UI_FONT=""
  TH_DOC_FONT=""
  [[ -f "$THEMES_FILE" ]] || return 0
  # awk emits KEY=VALUE lines; the loop below assigns the known keys.
  local kv
  kv="$(awk -v s="[themes.${theme}]" -v sa="[themes.${theme}.app]" '
    BEGIN { in_root=0; in_app=0 }
    $0 == s  { in_root=1; in_app=0; next }
    $0 == sa { in_root=0; in_app=1; next }
    /^\[/    { in_root=0; in_app=0; next }
    function value(line,   v) {
      v = line
      sub(/^[^=]*= *"?/, "", v)
      sub(/"?[[:space:]]*$/, "", v)
      return v
    }
    in_root && /^mode /          { print "TH_MODE=" value($0) }
    in_root && /^family /        { print "TH_FAMILY=" value($0) }
    in_root && /^wallpaper /     { print "TH_WALLPAPER=" value($0) }
    in_root && /^macos_accent /  { print "TH_MACOS_ACCENT=" value($0) }
    in_app  && /^gtk_theme /     { print "TH_GTK_THEME=" value($0) }
    in_app  && /^gtk_icon /      { print "TH_GTK_ICON=" value($0) }
    in_app  && /^gnome_shell /   { print "TH_GNOME_SHELL=" value($0) }
    in_app  && /^mono_font /     { print "TH_MONO_FONT=" value($0) }
    in_app  && /^ui_font /       { print "TH_UI_FONT=" value($0) }
    in_app  && /^document_font / { print "TH_DOC_FONT=" value($0) }
  ' "$THEMES_FILE" 2>/dev/null)"
  # Values come from wallpaper file names, so they are data: never eval them.
  local line key
  while IFS= read -r line; do
    key="${line%%=*}"
    case "$key" in
      TH_WALLPAPER | TH_MODE | TH_FAMILY | TH_MACOS_ACCENT | TH_GTK_THEME | TH_GTK_ICON | \
        TH_GNOME_SHELL | TH_UI_FONT | TH_MONO_FONT | TH_DOC_FONT)
        # printf -v assigns without evaluating (bash 3.1+, so macOS /bin/bash
        # is fine). No TH_* name is local in a caller, so this sets globals.
        printf -v "$key" '%s' "${line#*=}"
        ;;
    esac
  done <<<"$kv"
  return 0
}

# Resolve wallpaper light/dark paths from the loaded TH_FAMILY / TH_WALLPAPER.
# Sets globals: WP_LIGHT, WP_DARK, WP_FAMILY, MACOS_ACCENT
# Prefers paired `{family}-0.{png,jpg,webp}` (light) / `-1.*` (dark) frames,
# falls back to the theme's single `wallpaper` field for either variant.
_find_wallpaper_frame() {
  local wp_dir="$1" family="$2" idx="$3" ext
  [[ -n "$family" ]] || return 0
  for ext in png jpg jpeg webp; do [[ -f "$wp_dir/${family}-${idx}.$ext" ]] && {
    printf '%s\n' "$wp_dir/${family}-${idx}.$ext"; return 0
  }; done
  return 0
}

_resolve_theme_wallpapers() {
  local theme="$1"
  [[ -z "${TH_FAMILY:-}" ]] && _load_theme_fields "$theme"
  WP_FAMILY="${TH_FAMILY:-}"
  MACOS_ACCENT="${TH_MACOS_ACCENT:-}"

  local wp_dir="${DOTFILES_WALLPAPER_DIR:-$HOME/Pictures/Wallpapers}"
  WP_LIGHT="$(_find_wallpaper_frame "$wp_dir" "$WP_FAMILY" 0)"
  WP_DARK="$(_find_wallpaper_frame "$wp_dir" "$WP_FAMILY" 1)"

  local wp_field="${TH_WALLPAPER:-}"
  if [[ -n "$wp_field" && -f "$wp_field" ]]; then
    WP_LIGHT="${WP_LIGHT:-$wp_field}"
    WP_DARK="${WP_DARK:-$wp_field}"
  fi
  return 0
}

# Return the active wallpaper for the given mode (light|dark), falling back
# to the other variant if the requested one is missing.
_wallpaper_for_mode() {
  local mode="$1"
  if [[ "$mode" == "light" ]]; then
    printf '%s' "${WP_LIGHT:-$WP_DARK}"
  else
    printf '%s' "${WP_DARK:-$WP_LIGHT}"
  fi
}

# Resolve fonts to apply for this theme. Priority (per-slot):
#   1. Theme's TH_MONO_FONT / TH_UI_FONT / TH_DOC_FONT (from themes.toml)
#   2. Env var override (DOT_THEME_MONO_FONT etc.)
#   3. Empty -> skip that font (don't touch system state)
# Sets globals: FONT_MONO, FONT_UI, FONT_DOC
_resolve_fonts() {
  FONT_MONO="${TH_MONO_FONT:-${DOT_THEME_MONO_FONT:-}}"
  FONT_UI="${TH_UI_FONT:-${DOT_THEME_UI_FONT:-}}"
  FONT_DOC="${TH_DOC_FONT:-${DOT_THEME_DOC_FONT:-}}"
  return 0
}

# Resolve the GNOME Shell theme name (used only when the User Themes
# extension is enabled). Priority:
#   1. Theme's TH_GNOME_SHELL (from themes.toml)
#   2. Env override DOT_THEME_GNOME_SHELL
#   3. Match gtk_theme name — many shell themes ship under the same name
#      (Adwaita-dark, Yaru-dark, WhiteSur-Dark, Fluent-Dark, etc.)
#   4. Empty string ("") — GNOME's default Adwaita shell theme
_resolve_gnome_shell_theme() {
  local gtk="$1"
  SHELL_THEME="${TH_GNOME_SHELL:-${DOT_THEME_GNOME_SHELL:-}}"
  if [[ -z "$SHELL_THEME" && -n "$gtk" ]]; then
    # Only propose a shell theme when its dir actually exists — avoids
    # gsettings writing a name GNOME can't resolve.
    for dir in "/usr/share/themes" "$HOME/.themes" "$HOME/.local/share/themes"; do
      if [[ -d "$dir/$gtk/gnome-shell" ]]; then
        SHELL_THEME="$gtk"
        break
      fi
    done
  fi
  return 0
}

# Pick a cursor theme for the given mode (light|dark). Prefers env-var
# overrides, then Bibata Modern (widely installed), then Adwaita. Returns
# empty if nothing sensible is available.
_cursor_theme_for_mode() {
  local mode="$1" preferred=""
  if [[ "$mode" == "light" ]]; then
    preferred="${DOT_THEME_CURSOR_LIGHT:-Bibata-Modern-Ice}"
  else
    preferred="${DOT_THEME_CURSOR_DARK:-Bibata-Modern-Classic}"
  fi
  # Verify installed under either system or user cursor dirs.
  if [[ -d "/usr/share/icons/$preferred" || -d "$HOME/.icons/$preferred" || -d "$HOME/.local/share/icons/$preferred" ]]; then
    printf '%s' "$preferred"
    return
  fi
  # Fallback: Adwaita ships with GTK, always available.
  if [[ -d "/usr/share/icons/Adwaita" ]]; then
    printf '%s' "Adwaita"
    return
  fi
  printf ''
}

# Map macos_accent int → GNOME accent-color enum name (one of the 9 stock
# values GNOME 47+ accepts). Empty if unmapped/missing.
_macos_accent_to_gnome() {
  case "$1" in
    -1) echo "slate" ;;
    0) echo "red" ;;
    1) echo "orange" ;;
    2) echo "yellow" ;;
    3) echo "green" ;;
    4) echo "blue" ;;
    5) echo "purple" ;;
    6) echo "pink" ;;
    *) echo "" ;;
  esac
}

# Map macos_accent int → KDE-style hex (matches Breeze accent palette).
# Plasma 6.2+ reads AccentColor from kdeglobals [General]; older versions
# accept comma-separated RGB. We write the hex form and let Plasma parse.
_macos_accent_to_hex() {
  case "$1" in
    -1) echo "#4d4d4d" ;;
    0) echo "#da4453" ;;
    1) echo "#f67400" ;;
    2) echo "#f6bb00" ;;
    3) echo "#2ecc71" ;;
    4) echo "#3daee9" ;;
    5) echo "#9b59b6" ;;
    6) echo "#e91e63" ;;
    *) echo "" ;;
  esac
}

# _de_from_name <name>: the desktop environment in a lowercase session name,
# false when it names none. Specific desktops come before the generic gnome:
# several GNOME-derived shells (Budgie, Cinnamon, Unity) advertise themselves
# as `Foo:GNOME`, and their own handler should show in the status line.
_de_from_name() {
  local name
  for name in budgie cinnamon mate unity lxqt kde plasma xfce sway hyprland niri gnome; do
    [[ "$1" == *"$name"* ]] || continue
    printf '%s\n' "${name/#plasma/kde}"
    return 0
  done
  return 1
}

# _de_from_process: the desktop environment of the first well-known shell
# process that runs, false when none does.
_de_from_process() {
  local entry
  for entry in plasmashell:kde gnome-shell:gnome xfce4-session:xfce cinnamon:cinnamon \
    mate-session:mate sway:sway Hyprland:hyprland niri:niri; do
    pgrep -x "${entry%%:*}" >/dev/null 2>&1 || continue
    printf '%s\n' "${entry#*:}"
    return 0
  done
  return 1
}

# Detect the running Linux desktop environment. Priority:
#   1. $XDG_CURRENT_DESKTOP (set by every conformant DE launcher)
#   2. $DESKTOP_SESSION (older / fallback)
#   3. pgrep for well-known shell processes
# Returns one of: gnome, kde, xfce, mate, cinnamon, budgie, unity, lxqt,
#   sway, hyprland, niri, unknown.
_detect_linux_de() {
  local raw="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}"
  raw="$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')"
  _de_from_name "$raw" || _de_from_process || echo "unknown"
}

# The setters below skip an empty value, and set the calling handler's
# `changed` (bash's dynamic scope) when the desktop takes the value.

# _set_gsetting <schema> <key> <value>
_set_gsetting() {
  [[ -n "$3" ]] || return 0
  if gsettings set "$1" "$2" "$3" 2>/dev/null; then changed=1; fi
}

# _set_gtk_key <key> <value>: a key of the interface schema, which GTK apps
# honour under every desktop; nothing without gsettings.
_set_gtk_key() {
  command -v gsettings >/dev/null 2>&1 || return 0
  _set_gsetting org.gnome.desktop.interface "$1" "$2"
}

# _set_kdeglobal <group> <key> <value>: through the caller's $kwrite, the
# kwriteconfig it found; nothing without one.
_set_kdeglobal() {
  [[ -n "$3" && -n "$kwrite" ]] || return 0
  if "$kwrite" --file kdeglobals --group "$1" --key "$2" "$3" 2>/dev/null; then changed=1; fi
}

# _set_xsetting <property> <value>: a key of XFCE's xsettings channel.
_set_xsetting() {
  [[ -n "$2" ]] || return 0
  if xfconf-query -c xsettings -p "$1" -s "$2" 2>/dev/null; then changed=1; fi
}

# GNOME / Cinnamon / MATE / Budgie / Unity — everything speaking gsettings.
# Uses the org.gnome.desktop.* schema; other DEs mostly re-export the same
# keys (or ignore the ones they don't understand). Adds to CHANGED when a
# value was taken; returns 1 without gsettings.
_apply_gnome_family_desktop() {
  local mode="$1" gtk_theme="$2" gtk_icon="$3" color_scheme="$4"
  command -v gsettings >/dev/null 2>&1 || return 1
  local changed=0 lock_wp
  _resolve_fonts
  _resolve_gnome_shell_theme "$gtk_theme"
  _set_gtk_key color-scheme "$color_scheme"
  _set_gtk_key gtk-theme "$gtk_theme"
  _set_gtk_key icon-theme "$gtk_icon"
  _set_gtk_key cursor-theme "$(_cursor_theme_for_mode "$mode")"
  _set_gtk_key monospace-font-name "$FONT_MONO"
  _set_gtk_key font-name "$FONT_UI"
  _set_gtk_key document-font-name "$FONT_DOC"
  # GNOME Shell theme: only meaningful when the User Themes extension is
  # enabled. Writing to the schema is a no-op if it isn't installed.
  _set_gsetting org.gnome.shell.extensions.user-theme name "$SHELL_THEME"
  _set_gsetting org.gnome.desktop.background picture-uri "${WP_LIGHT:+file://$WP_LIGHT}"
  _set_gsetting org.gnome.desktop.background picture-uri-dark "${WP_DARK:+file://$WP_DARK}"
  # Lock screen: track the active mode's wallpaper (screensaver schema
  # only has one picture-uri key, no dark variant, so pick by mode).
  lock_wp="$(_wallpaper_for_mode "$mode")"
  [[ -z "$lock_wp" ]] ||
    gsettings set org.gnome.desktop.screensaver picture-uri "file://$lock_wp" 2>/dev/null || true
  _set_gtk_key accent-color "$(_macos_accent_to_gnome "$MACOS_ACCENT")"
  CHANGED=$((CHANGED + changed))
}

# _find_kwriteconfig: the Plasma-6 wrapper name, then the plain kwriteconfig,
# then v5; nothing when none is installed.
_find_kwriteconfig() {
  local name
  for name in kwriteconfig6 kwriteconfig kwriteconfig5; do
    command -v "$name" >/dev/null 2>&1 || continue
    printf '%s\n' "$name"
    return 0
  done
}

# _set_kde_scheme <scheme>: plasma-apply-colorscheme, or kdeglobals.
_set_kde_scheme() {
  if ! command -v plasma-apply-colorscheme >/dev/null 2>&1; then
    _set_kdeglobal General ColorScheme "$1"
  elif plasma-apply-colorscheme "$1" >/dev/null 2>&1; then
    changed=1
  fi
}

# _kde_draw_wallpaper <image>: plasma-apply-wallpaperimage, or a plasmashell
# script; false when neither is there or it fails.
_kde_draw_wallpaper() {
  if command -v plasma-apply-wallpaperimage >/dev/null 2>&1; then
    plasma-apply-wallpaperimage "$1" >/dev/null 2>&1
    return
  fi
  command -v qdbus >/dev/null 2>&1 || return 1
  qdbus org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
        var Desktops = desktops();
        for (i=0; i<Desktops.length; i++) {
          d = Desktops[i];
          d.wallpaperPlugin = 'org.kde.image';
          d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General'];
          d.writeConfig('Image', '$1');
        }" >/dev/null 2>&1
}

# KDE Plasma (5.24+ / 6.x) and LXQt (which uses Qt/kwriteconfig too).
# Prefers plasma-apply-* helpers when available; falls back to kwriteconfig
# and qdbus for wallpaper + KWin reload. Accent-color (Plasma 6.2+) written
# to kdeglobals; harmless on older versions.
_apply_kde_desktop() {
  local mode="$1" gtk_theme="$2" gtk_icon="$3"
  local scheme="BreezeDark" changed=0 kwrite cursor wp
  [[ "$mode" != "light" ]] || scheme="BreezeLight"
  kwrite="$(_find_kwriteconfig)"

  _set_kde_scheme "$scheme"
  _set_kdeglobal General AccentColor "$(_macos_accent_to_hex "$MACOS_ACCENT")"
  # GTK theme + icons for GTK apps running under Plasma (Firefox, GIMP, etc.)
  _set_gtk_key gtk-theme "$gtk_theme"
  _set_gtk_key icon-theme "$gtk_icon"
  # Plasma-native icon theme
  _set_kdeglobal Icons Theme "$gtk_icon"

  # Cursor theme: Plasma reads XCursorTheme from kdeglobals [General]; GTK
  # apps under Plasma also honour gsettings cursor-theme.
  cursor="$(_cursor_theme_for_mode "$mode")"
  _set_kdeglobal General XCursorTheme "$cursor"
  _set_gtk_key cursor-theme "$cursor"

  # Fonts: Plasma stores as CSV-ish under [General] font and fixed keys; GTK
  # apps under Plasma also honour the gsettings font keys.
  _resolve_fonts
  _set_kdeglobal General font "$FONT_UI"
  _set_kdeglobal General fixed "$FONT_MONO"
  _set_gtk_key monospace-font-name "$FONT_MONO"
  _set_gtk_key font-name "$FONT_UI"

  wp="$(_wallpaper_for_mode "$mode")"
  if [[ -n "$wp" ]] && _kde_draw_wallpaper "$wp"; then changed=1; fi

  # Reload KWin so accent + scheme changes propagate without logout.
  command -v qdbus >/dev/null 2>&1 && qdbus org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
  CHANGED=$((CHANGED + changed))
}

# _set_xfce_wallpaper <image>: XFCE stores the wallpaper per screen, monitor
# and workspace, so walk them all.
_set_xfce_wallpaper() {
  local prop
  [[ -n "$1" ]] || return 0
  while IFS= read -r prop; do
    [[ -n "$prop" ]] || continue
    if xfconf-query -c xfce4-desktop -p "$prop" -s "$1" 2>/dev/null; then changed=1; fi
  done < <(xfconf-query -c xfce4-desktop -l 2>/dev/null | grep -E '/last-image$' || true)
}

# XFCE — xfconf-query for xsettings (GTK theme / icons) + xfce4-desktop
# (wallpaper). XFCE doesn't have a native accent-color notion (accent comes
# from the GTK theme itself), so we skip that step here.
_apply_xfce_desktop() {
  local mode="$1" gtk_theme="$2" gtk_icon="$3"
  command -v xfconf-query >/dev/null 2>&1 || return 1
  local changed=0 prefer_dark=false
  [[ "$mode" != "dark" ]] || prefer_dark=true
  _resolve_fonts
  _set_xsetting /Net/ThemeName "$gtk_theme"
  _set_xsetting /Net/IconThemeName "$gtk_icon"
  _set_xsetting /Gtk/CursorThemeName "$(_cursor_theme_for_mode "$mode")"
  _set_xsetting /Gtk/FontName "$FONT_UI"
  _set_xsetting /Gtk/MonospaceFontName "$FONT_MONO"
  # Some XFCE builds expose a "prefer-dark-theme" hint.
  xfconf-query -c xsettings -p /Gtk/PreferDarkTheme -s "$prefer_dark" -n -t bool 2>/dev/null || true
  _set_xfce_wallpaper "$(_wallpaper_for_mode "$mode")"
  CHANGED=$((CHANGED + changed))
}

# _wlroots_draw_wallpaper <image>: with the tool that is running, swww or
# Hyprland's hyprpaper; false when neither is or it fails.
_wlroots_draw_wallpaper() {
  if command -v swww >/dev/null 2>&1 && pgrep -x swww-daemon >/dev/null 2>&1; then
    swww img "$1" --transition-type fade --transition-duration 1 >/dev/null 2>&1
  elif command -v hyprctl >/dev/null 2>&1 && pgrep -x Hyprland >/dev/null 2>&1; then
    hyprctl hyprpaper preload "$1" >/dev/null 2>&1 || true
    hyprctl hyprpaper wallpaper ",$1" >/dev/null 2>&1
  else
    return 1
  fi
}

# Wlroots-based Wayland compositors (sway, Hyprland, niri). Colour-scheme
# via gsettings (xdg-desktop-portal reads it), plus native wallpaper via
# swww (sway/niri/generic) or hyprctl (Hyprland-native). DMS's matugen
# still runs from reload_dms so dynamic accent colours also propagate.
_apply_wlroots_desktop() {
  local mode="$1" gtk_theme="$2" gtk_icon="$3"
  local color_scheme="prefer-dark" changed=0 wp
  [[ "$mode" != "light" ]] || color_scheme="prefer-light"
  _resolve_fonts
  _set_gtk_key color-scheme "$color_scheme"
  _set_gtk_key gtk-theme "$gtk_theme"
  _set_gtk_key icon-theme "$gtk_icon"
  _set_gtk_key cursor-theme "$(_cursor_theme_for_mode "$mode")"
  _set_gtk_key monospace-font-name "$FONT_MONO"
  _set_gtk_key font-name "$FONT_UI"
  _set_gtk_key accent-color "$(_macos_accent_to_gnome "$MACOS_ACCENT")"

  wp="$(_wallpaper_for_mode "$mode")"
  if [[ -n "$wp" ]] && _wlroots_draw_wallpaper "$wp"; then changed=1; fi
  CHANGED=$((CHANGED + changed))
}

# _desktop_handler <de>: the function that applies a theme to it, false when
# there is none.
_desktop_handler() {
  case "$1" in
    gnome | cinnamon | mate | budgie | unity | unknown) echo _apply_gnome_family_desktop ;;
    kde | lxqt) echo _apply_kde_desktop ;;
    xfce) echo _apply_xfce_desktop ;;
    sway | hyprland | niri) echo _apply_wlroots_desktop ;;
    *) return 1 ;;
  esac
}

# _reload_linux_desktop <theme> <mode> <gtk theme> <gtk icons>
_reload_linux_desktop() {
  local theme="$1" mode="$2" gtk_theme="$3" gtk_icon="$4"
  local color_scheme="prefer-dark" de handler changed
  # Resolve wallpaper + accent from themes.toml once — used by every DE branch.
  _resolve_theme_wallpapers "$theme"
  [[ "$mode" != "light" ]] || color_scheme="prefer-light"

  de="$(_detect_linux_de)"
  if ! handler="$(_desktop_handler "$de")"; then
    SKIPPED+=("desktop")
    _skip "Desktop" "no supported DE handler for '$de'"
    return
  fi
  CHANGED=0
  # A handler whose tool is missing changes nothing, which is said below.
  "$handler" "$mode" "$gtk_theme" "$gtk_icon" "$color_scheme" || true
  changed=$CHANGED
  _dms_follow_theme "$theme"

  if [[ $changed -gt 0 ]]; then
    RELOADED+=("desktop")
    _ok "Desktop" "$de: $mode, ${gtk_theme:-default}"
  else
    SKIPPED+=("desktop")
    _skip "Desktop" "$de: no changes applied"
  fi
}

# reload_desktop: set the desktop's scheme, themes, accent and wallpaper.
reload_desktop() {
  local theme="$1"
  # One awk pass over themes.toml — populates TH_* globals.
  _load_theme_fields "$theme"
  if [[ "$(uname -s)" == "Darwin" ]]; then
    _reload_macos_desktop "$theme" "${TH_MODE:-dark}"
  else
    _reload_linux_desktop "$theme" "${TH_MODE:-dark}" "${TH_GTK_THEME:-}" "${TH_GTK_ICON:-}"
  fi
}
