#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The theme state of dot-theme-sync, which sources this file: reads the
# active theme and the manifest, and writes the machine-local choice. Uses
# CHEZMOI_CFG, DATA_FILE, THEMES_FILE and the output helpers from
# dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# Read a key from chezmoi.toml's [data] section, then fall back to the
# repository defaults. Runtime theme state belongs in the machine-local file;
# the tracked data file only defines defaults for a fresh installation.
theme_data_value() {
  local key="${1:-}"
  local value=""
  if [[ -f "$CHEZMOI_CFG" ]]; then
    value="$(awk -F'"' -v key="$key" '
      /^\[data\]$/ { in_data=1; next }
      /^\[/ { in_data=0 }
      in_data && $0 ~ "^" key "[[:space:]]*=" { print $2; exit }
    ' "$CHEZMOI_CFG")"
  fi
  if [[ -z "$value" && -f "$DATA_FILE" ]]; then
    value="$(awk -F'"' -v key="$key" '$0 ~ "^" key "[[:space:]]*=" { print $2; exit }' "$DATA_FILE")"
  fi
  printf '%s\n' "$value"
}

# current_theme: the active theme's name.
current_theme() { theme_data_value theme; }

# current_theme_family: the active theme's family, else its name without -dark or -light.
current_theme_family() {
  local family
  family="$(theme_data_value theme_family)"
  if [[ -z "$family" ]]; then
    local theme
    theme="$(current_theme)"
    family="${theme%-dark}"
    [[ "$family" != "$theme" ]] || family="${theme%-light}"
  fi
  printf '%s\n' "$family"
}

# current_theme_mode: auto, dark or light: the stored preference, else the name's.
current_theme_mode() {
  local mode
  mode="$(theme_data_value theme_mode)"
  case "$mode" in
    auto | dark | light) printf '%s\n' "$mode" ;;
    *)
      local theme
      theme="$(current_theme)"
      [[ "$theme" == *-light ]] && printf 'light\n' || printf 'dark\n'
      ;;
  esac
}

# Atomically set a quoted key in chezmoi.toml's [data] table, creating the
# table when needed. Keeping mutable state here prevents `dot theme` from
# editing the tracked repository default.
set_machine_data_value() {
  local key="${1:-}" value="${2:-}"
  mkdir -p "$(dirname "$CHEZMOI_CFG")"
  local tmp_file
  tmp_file="$(umask 077 && mktemp)"
  awk -v key="$key" -v value="$value" '
    BEGIN { in_data=0; saw_data=0; wrote=0 }
    /^\[data\]$/ { in_data=1; saw_data=1; print; next }
    /^\[/ {
      if (in_data && !wrote) { printf "%s = \"%s\"\n", key, value; wrote=1 }
      in_data=0
      print
      next
    }
    in_data && $0 ~ "^" key "[[:space:]]*=" {
      if (!wrote) { printf "%s = \"%s\"\n", key, value; wrote=1 }
      next
    }
    { print }
    END {
      if (in_data && !wrote) printf "%s = \"%s\"\n", key, value
      else if (!saw_data) printf "\n[data]\n%s = \"%s\"\n", key, value
    }
  ' "$CHEZMOI_CFG" 2>/dev/null >"$tmp_file" || {
    printf '[data]\n%s = "%s"\n' "$key" "$value" >"$tmp_file"
  }
  if ! mv "$tmp_file" "$CHEZMOI_CFG"; then
    _err "Write" "failed to update $CHEZMOI_CFG"
    rm -f "$tmp_file"
    return 1
  fi
}

# Write resolved runtime state to chezmoi.toml's machine-local [data] table.
_theme_history_file() {
  printf '%s' "${XDG_STATE_HOME:-$HOME/.local/state}/dot/theme-history"
}

# Prepend `prev` to the history stack (most-recent-first), dedupe it out
# of the tail, and cap at 20 entries. Called from main() after a successful
# apply when the theme actually changed.
_record_theme_history() {
  local prev="${1:-}" new="${2:-}"
  [[ -z "$prev" || "$prev" == "$new" ]] && return 0
  local hist tmp
  hist="$(_theme_history_file)"
  mkdir -p "$(dirname "$hist")"
  tmp="$(mktemp)"
  {
    printf '%s\n' "$prev"
    [[ -f "$hist" ]] && grep -Fxv -- "$prev" "$hist" | head -19
  } >"$tmp" 2>/dev/null
  mv "$tmp" "$hist" 2>/dev/null || rm -f "$tmp"
}

# write_theme: check a theme name, then store it as this machine's choice.
write_theme() {
  local new_theme="${1:-}"
  local preference="${2:-manual}"
  # R5: validate input
  if [[ -z "$new_theme" ]]; then
    _err "Invalid" "theme name required"
    exit 1
  fi
  if [[ "$new_theme" =~ [^a-zA-Z0-9_-] ]]; then
    _err "Invalid" "theme name: $new_theme"
    exit 1
  fi
  # Existence check — catches typos before we regenerate configs against
  # a nonexistent theme (which would silently apply template fallbacks
  # and leave the desktop in a mixed state).
  if [[ -f "$THEMES_FILE" ]] && ! grep -q "^\[themes\.${new_theme}\]$" "$THEMES_FILE"; then
    _err "Unknown" "theme '$new_theme' — run 'dot theme list' to see available"
    exit 1
  fi

  local family mode
  family="${new_theme%-dark}"
  [[ "$family" != "$new_theme" ]] || family="${new_theme%-light}"
  [[ "$new_theme" == *-light ]] && mode="light" || mode="dark"

  set_machine_data_value theme "$new_theme"
  set_machine_data_value theme_family "$family"
  if [[ "$preference" == "auto" ]]; then
    set_machine_data_value theme_mode auto
  else
    set_machine_data_value theme_mode "$mode"
  fi
}

# Extract a value from [themes.<name>.app] section in themes.toml
# Usage: theme_app_value <theme> <key>
theme_app_value() {
  local theme="$1" key="$2"
  if [[ ! -f "$THEMES_FILE" ]]; then
    return 1
  fi
  # Parse the TOML: find the [themes.<theme>.app] section and extract key
  awk -v section="[themes.${theme}.app]" -v key="$key" '
    BEGIN { in_section = 0 }
    /^\[/ { in_section = ($0 == section) ? 1 : 0; next }
    in_section && $0 ~ "^" key " *= *" {
      gsub(/^[^"]*"/, ""); gsub(/".*$/, ""); print; exit
    }
  ' "$THEMES_FILE"
}

# Extract a top-level value from [themes.<name>] section in themes.toml
# Usage: theme_value <theme> <key>
theme_value() {
  local theme="$1" key="$2"
  if [[ ! -f "$THEMES_FILE" ]]; then
    return 1
  fi
  awk -v section="[themes.${theme}]" -v key="$key" '
    BEGIN { in_section = 0 }
    /^\[/ { in_section = ($0 == section) ? 1 : 0; next }
    in_section && $0 ~ "^" key " *= *" {
      gsub(/^[^"]*"/, ""); gsub(/".*$/, ""); print; exit
    }
  ' "$THEMES_FILE"
}

_theme_mode_for_name() {
  local theme="${1:-}"
  local mode
  mode="$(theme_value "$theme" mode 2>/dev/null || true)"
  case "$mode" in
    dark | light) printf '%s\n' "$mode" ;;
    *) [[ "$theme" == *-light ]] && printf 'light\n' || printf 'dark\n' ;;
  esac
}

_theme_family_for_name() {
  local theme="${1:-}" family
  family="$(theme_value "$theme" family 2>/dev/null || true)"
  if [[ -z "$family" ]]; then
    family="${theme%-dark}"
    [[ "$family" != "$theme" ]] || family="${theme%-light}"
  fi
  printf '%s\n' "$family"
}

_validate_theme_name() {
  local theme="${1:-}"
  if [[ -z "$theme" || "$theme" =~ [^a-zA-Z0-9_-] ]]; then
    _err "Invalid" "theme name: ${theme:-<empty>}"
    return 1
  fi
  if [[ -f "$THEMES_FILE" ]] && ! grep -q "^\[themes\.${theme}\]$" "$THEMES_FILE"; then
    _err "Unknown" "theme '$theme' — run 'dot theme list' to see available"
    return 1
  fi
}
