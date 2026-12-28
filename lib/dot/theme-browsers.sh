#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The browser target of dot-theme-sync, which sources this file: reports the
# browsers that follow the desktop and the Firefox profiles that hold the
# managed user.js. Uses PLATFORM, RELOADED, SKIPPED, join_lines and the
# output helpers from dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# firefox_profile_roots: the folder that holds this user's Firefox profiles.
firefox_profile_roots() {
  if [[ "$PLATFORM" == "Darwin" ]]; then
    printf '%s\n' "$HOME/Library/Application Support/Firefox/Profiles"
  else
    printf '%s\n' "$HOME/.mozilla/firefox"
  fi
}

# _native_browsers: the installed browsers that follow the desktop's scheme
# by themselves, one per line; a browser with two commands is named twice.
_native_browsers() {
  local entry
  if [[ "$PLATFORM" == "Darwin" ]]; then
    for entry in "Safari:Safari" "Google Chrome:Chrome" "Microsoft Edge:Edge"; do
      [[ ! -d "/Applications/${entry%%:*}.app" ]] || printf '%s\n' "${entry#*:}"
    done
    return 0
  fi
  for entry in google-chrome:Chrome google-chrome-stable:Chrome chromium:Chromium \
    chromium-browser:Chromium microsoft-edge:Edge microsoft-edge-stable:Edge; do
    ! command -v "${entry%%:*}" &>/dev/null || printf '%s\n' "${entry#*:}"
  done
}

# _firefox_summary <managed user.js>: one line on the Firefox profiles, which
# hold the content preference when they have a copy of the managed user.js.
_firefox_summary() {
  local managed="$1" root profile profiles=0 synced=0
  while IFS= read -r root; do
    for profile in "$root"/*; do
      [[ -d "$profile" ]] || continue
      profiles=$((profiles + 1))
      [[ -f "$profile/user.js" ]] || continue
      ! cmp -s "$managed" "$profile/user.js" || synced=$((synced + 1))
    done
  done < <(firefox_profile_roots)

  if [[ $synced -gt 0 ]]; then
    printf '%s\n' "Firefox content mode synced for ${synced} profile(s)"
  elif [[ $profiles -gt 0 ]]; then
    printf '%s\n' "Firefox content mode ready; link ~/.config/firefox/user.js into a profile to enforce it"
  else
    printf '%s\n' "Firefox content mode regenerated"
  fi
}

# _browsers_summary: one line per kind of browser that has the theme.
_browsers_summary() {
  local native scope="desktop color-scheme"
  local managed_firefox="${XDG_CONFIG_HOME:-$HOME/.config}/firefox/user.js"
  [[ "$PLATFORM" != "Darwin" ]] || scope="macOS appearance"
  native="$(_native_browsers | awk '!seen[$0]++' | join_lines ", ")"
  [[ -z "$native" ]] || printf '%s\n' "${native} follow ${scope}"
  [[ ! -f "$managed_firefox" ]] || _firefox_summary "$managed_firefox"
}

# reload_browsers: report the browsers that follow the theme.
reload_browsers() {
  local theme="$1" mode detail
  mode="$(theme_value "$theme" "mode" 2>/dev/null || echo "dark")"
  detail="$(_browsers_summary | join_lines "; ")"
  if [[ -z "$detail" ]]; then
    SKIPPED+=("browsers")
    _skip "Browsers" "no supported browsers detected"
    return
  fi
  RELOADED+=("browsers")
  _ok "Browsers" "${mode} via ${detail}"
}
