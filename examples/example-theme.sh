#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Example: Theme & wallpaper engine
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# --- dot theme commands (cross-shell; wallpaper-driven) ---
printf 'List available themes:            dot theme list\n'
printf 'Switch to a named theme:          dot theme set maui-light\n'
printf 'Toggle light/dark:                dot theme toggle\n'
printf 'Rebuild generated theme assets:   dot theme rebuild\n'
printf 'Set the desktop wallpaper:        dot theme wallpaper set ~/Pictures/wall.jpg\n'

# --- Underlying theme scripts (repo source of truth) ---
printf 'Theme switch engine:  %s\n' "$repo_root/plugins/theme/libexec/switch.sh"
printf 'Rebuild themes:       %s\n' "$repo_root/plugins/theme/libexec/rebuild-themes.sh"
printf 'Merge wallpaper:      %s\n' "$repo_root/plugins/theme/libexec/merge-wallpaper.sh"
printf 'Extract HEIC frames:  %s\n' "$repo_root/plugins/theme/libexec/extract-heic-frames.sh"

# The active theme is declared in defaults/.chezmoidata.toml:
printf 'Theme source of truth: %s (key: theme = "...")\n' "$repo_root/defaults/.chezmoidata.toml"

printf 'Theme example complete.\n'
