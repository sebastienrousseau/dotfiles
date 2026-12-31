#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The targets of a dot-theme-sync operation, which sources this file: every
# file it may change, the adapter that owns each, and the --plan report.
# Uses CHEZMOI_CFG, PLATFORM and the output helpers from dot-theme-sync.
# Sourced by dot-theme-sync; inherits set -euo pipefail
#
# Bash 3.2 compatible (macOS /bin/bash).

# _theme_transaction_target_lines FULL: theme_transaction_targets, then, when
# FULL is true and chezmoi is installed, every chezmoi-managed file; one per
# line, duplicates and empty lines left to the caller.
_theme_transaction_target_lines() {
  local target
  theme_transaction_targets
  if [[ "$1" == true ]] && command -v chezmoi >/dev/null 2>&1; then
    while IFS= read -r -d '' target; do
      printf '%s\n' "$target"
    done < <(chezmoi managed --include files --path-style absolute --nul-path-separator 2>/dev/null || true)
  fi
}

# All files directly or indirectly owned by one theme operation. Existing
# files are copied into the private operation directory before the first
# mutation; absent files are recorded so rollback can remove newly-created
# provider fragments.
theme_transaction_targets() {
  printf '%s\n' \
    "$CHEZMOI_CFG" \
    "$HOME/.config/ghostty/config" \
    "$HOME/.config/tmux/tmux.conf" \
    "$HOME/.config/alacritty/alacritty.toml" \
    "$HOME/.config/kitty/kitty.conf" \
    "$HOME/.config/nvim/colors/dotfiles.lua" \
    "$HOME/.config/nvim/lua/lualine/themes/dotfiles.lua" \
    "$HOME/.config/starship.toml" \
    "$HOME/.config/zsh/rc.d/10-env.zsh" \
    "$HOME/.config/zsh/.zshrc" \
    "$HOME/.gitconfig" \
    "$HOME/.config/fish/conf.d/env.fish" \
    "$HOME/.config/nushell/env.nu" \
    "$HOME/.codex/themes/dotfiles.tmTheme" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/palette.env" \
    "$HOME/.config/wezterm/wezterm.lua" \
    "$HOME/.config/foot/foot.ini" \
    "$HOME/.config/fuzzel/fuzzel.ini" \
    "$HOME/.config/vscode/settings.json" \
    "$HOME/.warp/themes/dotfiles.yaml" \
    "$HOME/.config/firefox/user.js" \
    "$HOME/.config/gtk-3.0/gtk.css" \
    "$HOME/.config/gtk-3.0/settings.ini" \
    "$HOME/.config/gtk-4.0/gtk.css" \
    "$HOME/.config/gtk-4.0/settings.ini" \
    "$HOME/.config/waybar/config.jsonc" \
    "$HOME/.config/waybar/style.css" \
    "$HOME/.config/niri/config.kdl" \
    "$HOME/.config/btop/themes/dotfiles.theme" \
    "$HOME/.config/k9s/skins/dotfiles.yaml" \
    "$HOME/.config/zellij/config.kdl" \
    "$HOME/.config/zathura/zathurarc" \
    "$HOME/.config/mako/config" \
    "$HOME/.config/swaylock/config" \
    "$HOME/.Xresources" \
    "$HOME/.codex/config.toml" \
    "$HOME/.claude/settings.json" \
    "$HOME/.gemini/settings.json" \
    "$HOME/.gemini/antigravity-cli/settings.json" \
    "$HOME/.qwen/settings.json" \
    "$HOME/.config/opencode/cli.json" \
    "${XDG_STATE_HOME:-$HOME/.local/state}/DankMaterialShell/session.json"
  if [[ "$PLATFORM" == "Darwin" ]]; then
    printf '%s\n' "$HOME/Library/Application Support/com.mitchellh.ghostty/config"
  else
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/DankMaterialShell/settings.json"
  fi
}

_theme_target_adapter() {
  local target="$1"
  case "$target" in
    "$CHEZMOI_CFG") THEME_TARGET_ADAPTER="theme-state" ;;
    "$HOME/.codex/config.toml" | "$HOME/.claude/settings.json" | "$HOME/.gemini/"* | "$HOME/.qwen/settings.json" | "$HOME/.config/opencode/cli.json")
      THEME_TARGET_ADAPTER="ai-provider"
      ;;
    *DankMaterialShell*) THEME_TARGET_ADAPTER="desktop-shell" ;;
    "$HOME/Library/Application Support/com.mitchellh.ghostty/config") THEME_TARGET_ADAPTER="ghostty-native" ;;
    *) THEME_TARGET_ADAPTER="chezmoi" ;;
  esac
}

_theme_plan_adapter() {
  _theme_target_adapter "$1"
  printf '%s\n' "$THEME_TARGET_ADAPTER"
}

_emit_theme_plan_change() {
  local adapter="$1" target="$2" kind="$3" required="$4" reload="${5:-}"
  local before_hash=""
  [[ "$kind" == "file" && -f "$target" ]] && before_hash="$(_theme_txn_hash "$target")"
  if [[ "$plan_first" == "0" ]]; then
    printf ',\n'
  fi
  plan_first=0
  printf '    {"adapter":"%s","target":"%s","kind":"%s","required":%s' \
    "$(_theme_txn_json_escape "$adapter")" \
    "$(_theme_txn_json_escape "$target")" \
    "$kind" "$required"
  [[ -n "$before_hash" ]] && printf ',"before_hash":"%s"' "$before_hash"
  [[ -n "$reload" ]] && printf ',"reload":"%s"' "$(_theme_txn_json_escape "$reload")"
  printf '}'
}

# emit_theme_plan_json: the plan as the versioned JSON contract.
emit_theme_plan_json() {
  local target="$1" preference="$2" operation_id="$3"
  local desired_family desired_mode previous previous_family previous_mode previous_preference
  desired_family="$(_theme_family_for_name "$target")"
  desired_mode="$(_theme_mode_for_name "$target")"
  previous="$(current_theme)"
  previous_family="$(current_theme_family)"
  previous_mode="$(_theme_mode_for_name "$previous")"
  previous_preference="$(current_theme_mode)"

  printf '{\n'
  printf '  "schema_version": "1.0",\n'
  printf '  "operation_id": "%s",\n' "$(_theme_txn_json_escape "$operation_id")"
  printf '  "operation": "theme.apply",\n'
  printf '  "desired": {"name":"%s","family":"%s","mode":"%s","preference":"%s"},\n' \
    "$(_theme_txn_json_escape "$target")" "$(_theme_txn_json_escape "$desired_family")" \
    "$desired_mode" "$preference"
  printf '  "previous": {"name":"%s","family":"%s","mode":"%s","preference":"%s"},\n' \
    "$(_theme_txn_json_escape "$previous")" "$(_theme_txn_json_escape "$previous_family")" \
    "$previous_mode" "$previous_preference"
  printf '  "changes": [\n'
  local plan_first=1 path adapter required
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    [[ "$path" == "$CHEZMOI_CFG" || -f "$path" ]] || continue
    adapter="$(_theme_plan_adapter "$path")"
    required=true
    [[ "$adapter" == "ai-provider" || "$adapter" == "desktop-shell" ]] && required=false
    _emit_theme_plan_change "$adapter" "$path" file "$required" ""
  done < <(theme_transaction_targets | awk '!seen[$0]++')
  _emit_theme_plan_change "ghostty" "running Ghostty instances" ipc false "reload-config/SIGUSR2"
  _emit_theme_plan_change "kitty" "running Kitty instances" ipc false "SIGUSR1"
  _emit_theme_plan_change "tmux" "running tmux server" ipc false "source-file"
  _emit_theme_plan_change "desktop" "$PLATFORM appearance" desktop false "platform adapter"
  _emit_theme_plan_change "wallpaper" "$desired_family" desktop false "wallpaper adapter"
  _emit_theme_plan_change "browsers" "installed browsers" ipc false "appearance inheritance"
  _emit_theme_plan_change "nvim" "running Neovim servers" ipc false "remote-expr"
  printf '\n  ],\n'
  printf '  "warnings": ['
  if ! command -v chezmoi >/dev/null 2>&1; then
    printf '{"code":"CHEZMOI_NOT_FOUND","message":"required chezmoi renderer is not installed"}'
  fi
  printf ']\n'
  printf '}\n'
}

# emit_theme_plan_human: the plan as a short report.
emit_theme_plan_human() {
  local target="$1" preference="$2" operation_id="$3" count=0 path
  printf '%s\n\n' "${BOLD}${CYAN}dot-theme-sync plan${RESET}"
  _info "Operation" "$operation_id"
  _info "Theme" "$target ($preference)"
  while IFS= read -r path; do
    [[ "$path" == "$CHEZMOI_CFG" || -f "$path" ]] && count=$((count + 1))
  done < <(theme_transaction_targets | awk '!seen[$0]++')
  _info "Files" "$count installed target(s) would be staged and atomically restored on failure"
  _info "Reload" "ghostty kitty tmux desktop wallpaper browsers nvim"
  _ok "Plan" "pure preview complete — no writes, reloads, or network access"
}
