#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# plugins/theme/libexec/sync/dms.sh: the DankMaterialShell target of dot-theme-sync.
# _dms_sync_session keeps solar "location" or "time" daylight switching,
# honours DMS_THEME_AUTO_MODE and resolves PNG/HEIC wallpaper frames;
# _dms_terminals_always_dark and _dms_link_browser_css are run against
# fixture files.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dms-daylight.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# dot-theme-sync's _sed_i, for the session fallback without python3.
_sed_i() { sed -i.bak "$@" && rm -f "${!#}.bak"; }
source "$REPO_ROOT/plugins/theme/libexec/sync/dms.sh"

# A PATH with sed but no python3.
NOPY="$WORK/nopy"
mkdir -p "$NOPY"
ln -s "$(command -v sed)" "$NOPY/sed"
ln -s "$(command -v rm)" "$NOPY/rm"

WP_DIR="$WORK/wallpapers"
mkdir -p "$WP_DIR"
: >"$WP_DIR/Goldengate-0.png"
: >"$WP_DIR/Goldengate-1.png"
: >"$WP_DIR/Altai.heic"

test_start "dms_sync_session_prefers_location_mode_when_weather_location_set"
SESSION="$WORK/session-location.json"
printf '{"themeModeAutoEnabled": false, "weatherLocation": "City of London, England", "isLightMode": false}\n' >"$SESSION"
_dms_sync_session "goldengate-dark" "$SESSION" "$WP_DIR"
assert_equals 0 $? "returns 0"
python3 - "$SESSION" "$WP_DIR" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1]))
wp = sys.argv[2]
assert d["themeModeAutoEnabled"] is True
assert d["themeModeAutoMode"] == "location", d["themeModeAutoMode"]
assert d["wallpaperPathLight"] == os.path.join(wp, "Goldengate-0.png")
assert d["wallpaperPathDark"] == os.path.join(wp, "Goldengate-1.png")
assert d["wallpaperPath"] == os.path.join(wp, "Goldengate-1.png")
PY
assert_equals 0 $? "location mode and dark PNG wallpaper synced"

test_start "dms_sync_session_falls_back_to_time_when_no_location"
SESSION="$WORK/session-time.json"
printf '{"themeModeAutoEnabled": false, "weatherLocation": "", "isLightMode": true}\n' >"$SESSION"
_dms_sync_session "goldengate-light" "$SESSION" "$WP_DIR"
assert_equals 0 $? "returns 0"
python3 - "$SESSION" "$WP_DIR" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1]))
wp = sys.argv[2]
assert d["themeModeAutoMode"] == "time", d["themeModeAutoMode"]
assert d["wallpaperPath"] == os.path.join(wp, "Goldengate-0.png")
PY
assert_equals 0 $? "time fallback and light PNG wallpaper synced"

test_start "dms_sync_session_honors_override_mode_and_heic_fallback"
SESSION="$WORK/session-override.json"
printf '{"weatherLocation": "City of London, England", "isLightMode": true}\n' >"$SESSION"
DMS_THEME_AUTO_MODE="time" _dms_sync_session "altai-light" "$SESSION" "$WP_DIR"
assert_equals 0 $? "returns 0"
python3 - "$SESSION" "$WP_DIR" <<'PY'
import json, os, sys
d = json.load(open(sys.argv[1]))
wp = sys.argv[2]
assert d["themeModeAutoMode"] == "time", d["themeModeAutoMode"]
assert d["wallpaperPathLight"] == os.path.join(wp, "Altai.heic")
assert d["wallpaperPathDark"] == os.path.join(wp, "Altai.heic")
assert d["wallpaperPath"] == os.path.join(wp, "Altai.heic")
PY
assert_equals 0 $? "override mode and HEIC fallback applied"

test_start "dms_sync_session_without_python_sets_time_mode"
SESSION="$WORK/session-nopy.json"
printf '{"themeModeAutoEnabled": false, "themeModeAutoMode": "location"}\n' >"$SESSION"
(
  export PATH="$NOPY"
  hash -r
  _dms_sync_session "goldengate-dark" "$SESSION" "$WP_DIR"
)
assert_file_contains "$SESSION" '"themeModeAutoEnabled": true' "auto mode enabled by sed"
assert_file_contains "$SESSION" '"themeModeAutoMode": "time"' "time mode set by sed"

test_start "dms_terminals_always_dark_honors_env_and_settings"
SETTINGS_ON="$WORK/on.json"
SETTINGS_OFF="$WORK/off.json"
printf '{"terminalsAlwaysDark": true}\n' >"$SETTINGS_ON"
printf '{"terminalsAlwaysDark": false}\n' >"$SETTINGS_OFF"
assert_true "_dms_terminals_always_dark '$SETTINGS_ON'" "true when settings enables terminalsAlwaysDark"
assert_false "_dms_terminals_always_dark '$SETTINGS_OFF'" "false when settings disables terminalsAlwaysDark"
assert_false "_dms_terminals_always_dark '$WORK/missing.json'" "false when settings file missing"
assert_true "DOT_TERMINALS_ALWAYS_DARK=1 _dms_terminals_always_dark '$SETTINGS_OFF'" "env=1 overrides false setting"
assert_false "DOT_TERMINALS_ALWAYS_DARK=0 _dms_terminals_always_dark '$SETTINGS_ON'" "env=0 overrides true setting"
assert_false "PATH='$NOPY' _dms_terminals_always_dark '$SETTINGS_ON'" "false when python3 is missing"

test_start "dms_link_browser_css_is_idempotent_and_safe"
CSS="$WORK/firefox.css"
PROFILE="$WORK/profile"
assert_false "_dms_link_browser_css '$CSS' '$PROFILE'" "no-op when CSS and profile missing"
printf '/* dms */\n' >"$CSS"
mkdir -p "$PROFILE"
assert_true "_dms_link_browser_css '$CSS' '$PROFILE'" "links CSS into profile chrome/userChrome.css"
USER_CHROME="$PROFILE/chrome/userChrome.css"
assert_file_contains "$USER_CHROME" "@import url(\"file://$CSS\");" "contains file import"
assert_true "_dms_link_browser_css '$CSS' '$PROFILE'" "second call succeeds idempotently"
assert_equals "1" "$(grep -cF "$CSS" "$USER_CHROME")" "import line is not duplicated"

test_start "dms_link_browser_css_appends_to_an_existing_user_chrome"
PROFILE2="$WORK/profile2"
mkdir -p "$PROFILE2/chrome"
printf '/* mine */\n' >"$PROFILE2/chrome/userChrome.css"
assert_true "_dms_link_browser_css '$CSS' '$PROFILE2'" "links into an existing userChrome.css"
assert_file_contains "$PROFILE2/chrome/userChrome.css" "@import url(\"file://$CSS\");" "import appended"
assert_file_contains "$PROFILE2/chrome/userChrome.css" "/* mine */" "existing rules kept"

test_summary
