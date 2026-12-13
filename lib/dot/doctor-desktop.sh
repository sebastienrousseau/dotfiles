#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by scripts/diagnostics/doctor.sh: the desktop (niri + DMS) health
# checks of `dot doctor`. Uses doctor's _ok/_warn/_fail/_section and check_cmd.
#
# Checks are silent no-ops when neither niri nor DMS is present on the host
# (macOS, servers, headless Linux).

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_LIB_DOCTOR_DESKTOP_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_DOCTOR_DESKTOP_LOADED=1

_doctor_desktop() {
  local xdg_cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
  local xdg_state="${XDG_STATE_HOME:-$HOME/.local/state}"
  local niri_cfg="$xdg_cfg/niri/config.kdl"
  local dms_dir="$xdg_cfg/dms"
  local dms_link="$xdg_cfg/DankMaterialShell"
  local dms_settings="$dms_dir/settings.json"
  local dms_session="$xdg_state/DankMaterialShell/session.json"

  # Skip on machines/sandboxes where neither niri nor DMS is configured.
  if [[ ! -f "$niri_cfg" && ! -d "$dms_dir" && ! -L "$dms_link" ]]; then
    return 0
  fi

  _section "Desktop (niri & DMS)"

  # 1. niri config validation
  if check_cmd niri && [[ -f "$niri_cfg" ]]; then
    if niri validate -c "$niri_cfg" >/dev/null 2>&1; then
      _ok "niri config" "valid"
    else
      _fail "niri config" "invalid ($niri_cfg)"
    fi
  fi

  # 2. DankMaterialShell symlink health
  if [[ -L "$dms_link" ]]; then
    local target
    target="$(readlink "$dms_link")"
    if [[ "$target" == "dms" || "$target" == "$dms_dir" ]]; then
      _ok "DMS config link" "DankMaterialShell -> $target"
    else
      _warn "DMS config link" "unexpected target: $target"
    fi
  elif [[ -d "$dms_dir" ]]; then
    _warn "DMS config link" "missing ~/.config/DankMaterialShell -> dms"
  fi

  # 3. Overview blur include consistency
  if [[ -f "$dms_settings" && -f "$niri_cfg" ]] && command -v python3 >/dev/null 2>&1; then
    if python3 - "$dms_settings" <<'PY' 2>/dev/null; then
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    sys.exit(0 if json.load(f).get("blurWallpaperOnOverview") is True else 1)
PY
      if grep -qF 'include "dms/wpblur.kdl"' "$niri_cfg"; then
        _ok "DMS wpblur" "included in niri config"
      else
        _warn "DMS wpblur" "blurWallpaperOnOverview is true but dms/wpblur.kdl is not included"
      fi
    fi
  fi

  # 4. DMS session wallpaper paths exist and avoid HEIC when possible
  if [[ -f "$dms_session" ]] && command -v python3 >/dev/null 2>&1; then
    local wp_report
    wp_report="$(python3 - "$dms_session" <<'PY' 2>/dev/null || true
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
    else
      local line
      while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        case "$line" in
          missing:*) _warn "DMS wallpaper" "${line#missing:}" ;;
          heic:*) _warn "DMS wallpaper HEIC" "${line#heic:} (prefer PNG/JPG/WEBP for matugen)" ;;
        esac
      done <<<"$wp_report"
    fi
  fi
}
