#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# (extracts _dms_sync_session from bin/dot-theme-sync for hermetic execution)
# Unit tests for _dms_sync_session in bin/dot-theme-sync.
# Verifies solar "location" vs "time" daylight switching, DMS_THEME_AUTO_MODE
# overrides, and PNG/HEIC wallpaper frame resolution for light/dark modes.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dms-daylight.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# Extract only _dms_sync_session so we test the real function hermetically
# without running dot-theme-sync's top-level CLI entrypoint.
FUNC_FILE="$WORK/dms_sync_session.sh"
awk '/^_dms_sync_session\(\) \{/,/^}$/' "$REPO_ROOT/bin/dot-theme-sync" >"$FUNC_FILE"
assert_true "[[ -s '$FUNC_FILE' ]]" "extracted _dms_sync_session function"
source "$FUNC_FILE"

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

test_summary
