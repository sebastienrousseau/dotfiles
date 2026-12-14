#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The DankMaterialShell (DMS) target of dot-theme-sync, which sources this
# file: session.json daylight mode and wallpaper frames, the terminals'
# always-dark preference, and the browser userChrome.css link. Uses _sed_i
# from dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# _dms_sync_session <theme> <session_json> <wp_dir>: keep DMS in automatic
# light/dark mode across restarts. themeModeAutoMode prefers solar
# "location" when weatherLocation is set, "time" otherwise, and
# DMS_THEME_AUTO_MODE overrides both. wallpaperPath, Light and Dark point to
# the family's PNG/JPG/WEBP frames: DMS's matugen worker reads wallpaperPath
# and crashes on Apple's dynamic HEIC. Without python3 only the mode is set.
_dms_sync_session() {
  local theme="$1" session="$2" wp_dir="$3"
  if ! command -v python3 >/dev/null 2>&1; then
    _sed_i \
      -e 's/"themeModeAutoEnabled": *false/"themeModeAutoEnabled": true/' \
      -e 's/"themeModeAutoMode": *"[^"]*"/"themeModeAutoMode": "time"/' \
      "$session"
    return
  fi
  DMS_THEME="$theme" DMS_SESSION="$session" DMS_WP_DIR="$wp_dir" \
    DMS_THEME_AUTO_MODE="${DMS_THEME_AUTO_MODE:-}" \
    python3 - <<'PY' 2>/dev/null
import json, os

theme = os.environ['DMS_THEME']
session = os.environ['DMS_SESSION']
wp_dir = os.environ['DMS_WP_DIR']
override_mode = os.environ.get('DMS_THEME_AUTO_MODE', '').strip()
family = theme[:-5] if theme.endswith('-dark') else (theme[:-6] if theme.endswith('-light') else theme)


def resolve(idx, fallback_ext='heic'):
  entries = os.listdir(wp_dir) if os.path.isdir(wp_dir) else []
  by_lower = {name.lower(): name for name in entries}
  for ext in ('png', 'jpg', 'webp'):
    target = f"{family}-{idx}.{ext}"
    match = target if target in entries else by_lower.get(target.lower())
    if match:
      cand = os.path.join(wp_dir, match)
      if os.path.isfile(cand):
        return cand
  fallback = f"{family}.{fallback_ext}"
  match = fallback if fallback in entries else by_lower.get(fallback.lower())
  if match:
    cand = os.path.join(wp_dir, match)
    if os.path.isfile(cand):
      return cand
  return None


with open(session, encoding='utf-8') as f:
  d = json.load(f)

d['themeModeAutoEnabled'] = True
if override_mode in ('location', 'time'):
  d['themeModeAutoMode'] = override_mode
elif str(d.get('weatherLocation') or '').strip():
  d['themeModeAutoMode'] = 'location'
else:
  d['themeModeAutoMode'] = 'time'

wp_light = resolve(0)
wp_dark = resolve(1)
if wp_light:
  d['wallpaperPathLight'] = wp_light
if wp_dark:
  d['wallpaperPathDark'] = wp_dark
active = wp_dark if not d.get('isLightMode') else wp_light
if active:
  d['wallpaperPath'] = active

with open(session, 'w', encoding='utf-8') as f:
  json.dump(d, f, indent=2)
PY
}

# _dms_terminals_always_dark <settings_json>: whether terminals stay on the
# dark palette variant during daylight mode. DOT_TERMINALS_ALWAYS_DARK
# (1/true/yes or 0/false/no) wins over terminalsAlwaysDark in settings.json.
_dms_terminals_always_dark() {
  local settings="$1"
  case "${DOT_TERMINALS_ALWAYS_DARK:-}" in
    1 | true | yes) return 0 ;;
    0 | false | no) return 1 ;;
  esac
  [[ -f "$settings" ]] || return 1
  command -v python3 >/dev/null 2>&1 || return 1
  python3 - "$settings" <<'PY' 2>/dev/null
import json, sys
with open(sys.argv[1], encoding='utf-8') as f:
  d = json.load(f)
sys.exit(0 if d.get('terminalsAlwaysDark') is True else 1)
PY
}

# _dms_link_browser_css <css_file> <profile_dir>: idempotently wire DMS's
# generated firefox.css / zen.css into <profile_dir>/chrome/userChrome.css.
# Returns 1 (no-op) when either path does not exist; never duplicates @import.
_dms_link_browser_css() {
  local css_file="$1" profile_dir="$2"
  [[ -f "$css_file" && -d "$profile_dir" ]] || return 1
  local user_chrome="$profile_dir/chrome/userChrome.css"
  mkdir -p "$profile_dir/chrome"
  if [[ -f "$user_chrome" ]] && grep -qF "$css_file" "$user_chrome"; then
    return 0
  fi
  printf '@import url("file://%s");\n' "$css_file" >>"$user_chrome"
}
