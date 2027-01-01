#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/doctor/libexec/diagnose.sh: the desktop (niri + DMS) health
# checks of `dot doctor`. Uses doctor's _ok/_warn/_fail/_section and check_cmd.
#
# Checks are silent no-ops when neither niri nor DMS is present on the host
# (macOS, servers, headless Linux).

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_DOCTOR_DESKTOP_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_DOCTOR_DESKTOP_LOADED=1

# shellcheck source=../../../../lib/dot/source-tree.sh
source "${DOT_SDK:-${BASH_SOURCE[0]%/*}/../../../../lib/dot}/source-tree.sh"

# _doctor_desktop_niri <niri_cfg>: niri validates its config.
_doctor_desktop_niri() {
  check_cmd niri && [[ -f "$1" ]] || return 0
  if niri validate -c "$1" >/dev/null 2>&1; then
    _ok "niri config" "valid"
  else
    _fail "niri config" "invalid ($1)"
  fi
}

# _doctor_desktop_dms_link <dms_link> <dms_dir>: ~/.config/DankMaterialShell
# points at the dms directory. The dotfiles make that link, so an account that
# never had them does not miss it.
_doctor_desktop_dms_link() {
  local dms_link="$1" dms_dir="$2" target
  if [[ -L "$dms_link" ]]; then
    target="$(readlink "$dms_link")"
    if [[ "$target" == "dms" || "$target" == "$dms_dir" ]]; then
      _ok "DMS config link" "DankMaterialShell -> $target"
    else
      _warn "DMS config link" "unexpected target: $target"
    fi
  elif [[ -d "$dms_dir" ]] && ! dot_home_without_source; then
    _warn "DMS config link" "missing ~/.config/DankMaterialShell -> dms"
  fi
}

# _doctor_desktop_wpblur <dms_settings> <niri_cfg>: with
# blurWallpaperOnOverview on, niri includes dms/wpblur.kdl.
_doctor_desktop_wpblur() {
  [[ -f "$1" && -f "$2" ]] && command -v python3 >/dev/null 2>&1 || return 0
  python3 - "$1" <<'PY' 2>/dev/null || return 0
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    sys.exit(0 if json.load(f).get("blurWallpaperOnOverview") is True else 1)
PY
  if grep -qE '^ *include (optional=true )?"dms/wpblur\.kdl"' "$2"; then
    _ok "DMS wpblur" "included in niri config"
  else
    _warn "DMS wpblur" "blurWallpaperOnOverview is true but dms/wpblur.kdl is not included"
  fi
}

# _doctor_desktop_wallpapers <dms_session>: the session's wallpaper paths
# exist and avoid HEIC, which matugen cannot always decode.
_doctor_desktop_wallpapers() {
  [[ -f "$1" ]] && command -v python3 >/dev/null 2>&1 || return 0
  local wp_report line
  wp_report="$(
    python3 - "$1" <<'PY' 2>/dev/null || true
import json, os, sys
with open(sys.argv[1], encoding="utf-8") as f:
    d = json.load(f)
issues = []
for key in ("wallpaperPath", "wallpaperPathLight", "wallpaperPathDark"):
    path = d.get(key)
    if not path:
        continue
    if not os.path.isfile(path):
        issues.append(f"missing:{key}:{path}")
    elif path.lower().endswith(".heic"):
        issues.append(f"heic:{key}:{path}")
print("\n".join(issues))
PY
  )"
  if [[ -z "$wp_report" ]]; then
    _ok "DMS wallpapers" "configured frames exist (non-HEIC)"
    return 0
  fi
  while IFS= read -r line; do
    case "$line" in
      missing:*) _warn "DMS wallpaper" "${line#missing:}" ;;
      heic:*) _warn "DMS wallpaper HEIC" "${line#heic:} (prefer PNG/JPG/WEBP for matugen)" ;;
    esac
  done <<<"$wp_report"
}

_doctor_desktop() {
  local xdg_cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
  local xdg_state="${XDG_STATE_HOME:-$HOME/.local/state}"
  local niri_cfg="$xdg_cfg/niri/config.kdl"
  local dms_dir="$xdg_cfg/dms"
  local dms_link="$xdg_cfg/DankMaterialShell"

  # Skip on machines/sandboxes where neither niri nor DMS is configured.
  if [[ ! -f "$niri_cfg" && ! -d "$dms_dir" && ! -L "$dms_link" ]]; then
    return 0
  fi

  _section "Desktop (niri & DMS)"
  _doctor_desktop_niri "$niri_cfg"
  _doctor_desktop_dms_link "$dms_link" "$dms_dir"
  _doctor_desktop_wpblur "$dms_dir/settings.json" "$niri_cfg"
  _doctor_desktop_wallpapers "$xdg_state/DankMaterialShell/session.json"
}
