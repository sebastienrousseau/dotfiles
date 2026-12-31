#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for plugins/doctor/libexec/diagnose/desktop.sh.
# Exercises all branches: no-op on non-niri/DMS hosts, niri validate ok/fail,
# DankMaterialShell symlink ok/warn/missing, wpblur.kdl include check, and
# DMS session wallpaper existence/HEIC warnings.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/doctor-desktop.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export XDG_CONFIG_HOME="$WORK/config"
export XDG_STATE_HOME="$WORK/state"
EVENTS="$WORK/events.log"

_section() { printf 'SECTION:%s\n' "$1" >>"$EVENTS"; }
_ok() { printf 'OK:%s:%s\n' "$1" "$2" >>"$EVENTS"; }
_warn() { printf 'WARN:%s:%s\n' "$1" "$2" >>"$EVENTS"; }
_fail() { printf 'FAIL:%s:%s\n' "$1" "$2" >>"$EVENTS"; }

FAKE_PRESENT=""
check_cmd() {
  case " $FAKE_PRESENT " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}
niri() {
  [[ "$1 $2" == "validate -c" ]] || return 2
  return "${FAKE_NIRI_VALIDATE_RC:-0}"
}

chezmoi() { printf '%s\n' "$WORK"; } # the account has a source

source "$REPO_ROOT/plugins/doctor/libexec/diagnose/desktop.sh"

test_start "doctor_desktop_resource_guard_is_idempotent"
source "$REPO_ROOT/plugins/doctor/libexec/diagnose/desktop.sh"
assert_equals 0 $? "re-sourcing returns 0"

test_start "doctor_desktop_noop_when_neither_niri_nor_dms_present"
: >"$EVENTS"
FAKE_PRESENT=""
rm -rf "$XDG_CONFIG_HOME" "$XDG_STATE_HOME"
_doctor_desktop
assert_equals 0 $? "a host without niri or DMS returns 0"
assert_equals "" "$(cat "$EVENTS")" "silent on hosts without niri or DMS"

test_start "doctor_desktop_reports_healthy_niri_dms_setup"
mkdir -p "$XDG_CONFIG_HOME/niri" "$XDG_CONFIG_HOME/dms" "$XDG_STATE_HOME/DankMaterialShell" "$WORK/wp"
ln -sfn "dms" "$XDG_CONFIG_HOME/DankMaterialShell"
printf 'include optional=true "dms/wpblur.kdl"\n' >"$XDG_CONFIG_HOME/niri/config.kdl"
printf '{"blurWallpaperOnOverview": true}\n' >"$XDG_CONFIG_HOME/dms/settings.json"
: >"$WORK/wp/light.png"
: >"$WORK/wp/dark.png"
printf '{"wallpaperPath": "%s/wp/dark.png", "wallpaperPathLight": "%s/wp/light.png", "wallpaperPathDark": "%s/wp/dark.png"}\n' "$WORK" "$WORK" "$WORK" >"$XDG_STATE_HOME/DankMaterialShell/session.json"

: >"$EVENTS"
FAKE_PRESENT="niri dms"
FAKE_NIRI_VALIDATE_RC=0
_doctor_desktop
assert_equals 0 $? "a healthy desktop returns 0"
out="$(cat "$EVENTS")"
assert_contains "OK:niri config:valid" "$out" "reports valid niri config"
assert_contains "OK:DMS config link:DankMaterialShell -> dms" "$out" "reports healthy symlink"
assert_contains "OK:DMS wpblur:included in niri config" "$out" "reports wpblur include"
assert_contains "OK:DMS wallpapers:configured frames exist (non-HEIC)" "$out" "reports healthy wallpapers"

test_start "doctor_desktop_reports_invalid_config_bad_link_missing_wpblur_and_bad_wallpapers"
printf '// empty\n' >"$XDG_CONFIG_HOME/niri/config.kdl"
ln -sfn "/somewhere/else" "$XDG_CONFIG_HOME/DankMaterialShell"
printf '{"wallpaperPath": "%s/missing.png", "wallpaperPathDark": "%s/bad.heic"}\n' "$WORK" "$WORK" >"$XDG_STATE_HOME/DankMaterialShell/session.json"
: >"$WORK/bad.heic"

: >"$EVENTS"
FAKE_NIRI_VALIDATE_RC=1
_doctor_desktop
out="$(cat "$EVENTS")"
assert_contains "FAIL:niri config:invalid" "$out" "flags invalid niri config"
assert_contains "WARN:DMS config link:unexpected target" "$out" "warns on bad symlink target"
assert_contains "WARN:DMS wpblur:blurWallpaperOnOverview is true" "$out" "warns when wpblur.kdl missing"
assert_contains "WARN:DMS wallpaper:wallpaperPath:" "$out" "warns on missing wallpaper"
assert_contains "WARN:DMS wallpaper HEIC:wallpaperPathDark:" "$out" "warns on HEIC wallpaper"

test_start "doctor_desktop_warns_when_symlink_missing"
rm -f "$XDG_CONFIG_HOME/DankMaterialShell"
: >"$EVENTS"
FAKE_NIRI_VALIDATE_RC=0
_doctor_desktop
assert_contains "WARN:DMS config link:missing" "$(cat "$EVENTS")" "warns when symlink absent"

test_start "doctor_desktop_misses_no_link_that_the_dotfiles_never_made"
: >"$EVENTS"
(
  chezmoi() { printf '%s\n' "$WORK/not-there"; }
  _doctor_desktop
)
assert_not_contains "DMS config link" "$(cat "$EVENTS")" "an account without a source"

test_start "doctor_desktop_skips_niri_validate_without_niri"
: >"$EVENTS"
FAKE_PRESENT=""
_doctor_desktop
assert_not_contains "niri config" "$(cat "$EVENTS")" "no niri binary, no validation row"

test_start "doctor_desktop_skips_wallpapers_without_a_session"
rm -f "$XDG_STATE_HOME/DankMaterialShell/session.json"
: >"$EVENTS"
_doctor_desktop
assert_not_contains "DMS wallpaper" "$(cat "$EVENTS")" "no session.json, no wallpaper row"

test_summary
