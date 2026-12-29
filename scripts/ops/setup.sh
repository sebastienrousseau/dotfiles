#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Interactive setup for dotfiles preferences
# Usage: dot config init

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/../../lib/dot/ui.sh"

ui_init

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi"
CONFIG_FILE="$CONFIG_DIR/chezmoi.toml"
BACKUP_FILE="$CONFIG_DIR/chezmoi.toml.bak.$(date +%Y%m%d_%H%M%S)"

choose() {
  local prompt="$1"
  shift
  if [[ "${DOTFILES_NO_TUI:-0}" != "1" ]] && command -v gum >/dev/null 2>&1; then
    gum choose --cursor.foreground=212 --selected.foreground=212 --header "$prompt" "$@"
  else
    echo "$prompt" >&2
    select opt in "$@"; do
      # Empty for a number that is not in the menu: ask again.
      [[ -n "$opt" ]] || continue
      echo "$opt"
      return
    done
  fi
}

# prefer VARIABLE QUESTION y|n: set VARIABLE to true or false. Without an
# answer nothing is written.
prefer() {
  local rc=0 value=true
  ui_confirm "$2" "$3" || rc=$?
  ((rc <= 1)) || no_answer
  ((rc == 0)) || value=false
  printf -v "$1" '%s' "$value"
}

no_answer() {
  ui_err "No answer: nothing was changed. This setup asks its questions at a terminal"
  exit 1
}

# write_config: CONFIG_FILE from the answers below.
write_config() {
  mkdir -p "$CONFIG_DIR"
  cat >"$CONFIG_FILE" <<TOML
[data]
profile = "$profile"
theme = "$theme"

[data.features]
zsh = ${feature_zsh}
nvim = ${feature_nvim}
tmux = ${feature_tmux}
gui = ${feature_gui}
secrets = ${feature_secrets}

[data.aliases]
profile = "$alias_profile"

[data.aliases.policy]
strict_mode = ${strict_mode}

[data.aliases.buckets]
system = true
svn = true

[data.secrets]

[data.secrets.policy]
provider = "$secrets_provider"
auto_load = true
TOML
}

apply_dotfiles() {
  if command -v chezmoi >/dev/null 2>&1; then
    chezmoi apply
    ui_ok "Apply" "Complete"
  else
    ui_warn "chezmoi" "Not installed"
  fi
}

theme_choices=(
  macos-ai-dark macos-ai-light
  macos-bigsur-dark macos-bigsur-light
  macos-blue-dark macos-blue-light
  macos-blush-dark macos-blush-light
  macos-citrus-dark macos-citrus-light
  macos-green-dark macos-green-light
  macos-gridgreen-dark macos-gridgreen-light
  macos-heatmap-dark macos-heatmap-light
  macos-indigo-dark macos-indigo-light
  macos-miami-dark macos-miami-light
  macos-mojave-dark macos-mojave-light
  macos-monterey-dark macos-monterey-light
  macos-nova-dark macos-nova-light
  macos-orange-dark macos-orange-light
  macos-pink-dark macos-pink-light
  macos-purple-dark macos-purple-light
  macos-sequoia-dark macos-sequoia-light
  macos-silver-dark macos-silver-light
  macos-sonoma-dark macos-sonoma-light
  macos-tahoe-dark macos-tahoe-light
  macos-valentine-dark macos-valentine-light
  macos-ventura-dark macos-ventura-light
  macos-wave-dark macos-wave-light
  macos-yellow-dark macos-yellow-light
)

main() {
  ui_can_ask || no_answer
  ui_header "Dotfiles Setup"

  # prefer sets these by name.
  feature_zsh="" feature_nvim="" feature_tmux="" feature_gui="" feature_secrets="" strict_mode=""
  profile=$(choose "Select profile" laptop desktop server minimal)

  prefer feature_zsh "Enable Zsh config?" y
  prefer feature_nvim "Enable Neovim config?" y
  prefer feature_tmux "Enable tmux config?" y
  prefer feature_gui "Enable GUI extras (fonts/themes)?" y
  prefer feature_secrets "Enable secrets integration?" y

  alias_profile=$(choose "Alias profile" standard minimal)
  prefer strict_mode "Enable strict alias governance?" n

  secrets_provider=$(choose "Secrets provider" auto macos-keychain pass plain-enc)

  theme=$(choose "Theme" "${theme_choices[@]}")

  if [[ -f "$CONFIG_FILE" ]]; then
    cp "$CONFIG_FILE" "$BACKUP_FILE"
    ui_info "Backup" "$BACKUP_FILE"
  fi

  write_config
  ui_ok "Config" "Updated $CONFIG_FILE"

  if ui_confirm "Apply dotfiles now?" n; then
    apply_dotfiles
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main
fi
