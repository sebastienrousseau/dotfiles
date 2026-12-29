#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Example: Opt-in host hardening
#
# Backup, encryption checks and the opt-in firewall/telemetry/DNS controls.
#
# Backing module: plugins/doctor/libexec/doctor.sh
# Feature matrix: docs/reference/FEATURE-MATRIX.md
#
# Runnable and side-effect free: every command below is read-only or a help
# render, and HOME is redirected into a throwaway directory first, so
# scripts/qa/validate-examples.sh can execute this on a real workstation.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dot="$repo_root/bin/dot"

sandbox="$(mktemp -d -t dot-example.XXXXXX)"
trap 'rm -rf "$sandbox"' EXIT
mkdir -p "$sandbox/.config" "$sandbox/.local/share" "$sandbox/.local/state" \
  "$sandbox/.cache" "$sandbox/bin"
ln -sfn "$repo_root" "$sandbox/.dotfiles"
printf '#!/usr/bin/env bash\nexit 0\n' >"$sandbox/bin/chezmoi"
chmod +x "$sandbox/bin/chezmoi"

export HOME="$sandbox" \
  XDG_CONFIG_HOME="$sandbox/.config" \
  XDG_DATA_HOME="$sandbox/.local/share" \
  XDG_STATE_HOME="$sandbox/.local/state" \
  XDG_CACHE_HOME="$sandbox/.cache" \
  CHEZMOI_SOURCE_DIR="$repo_root" \
  PATH="$sandbox/bin:$PATH" \
  NO_COLOR=1 DOTFILES_SHOW_LOGO=0 DOTFILES_NO_TUI=1 \
  DOTFILES_NONINTERACTIVE=1 EDITOR=true PAGER=cat

printf '=== Opt-in host hardening ===\n\n'

# The commands of this group, each with the line `dot help` has for it. One
# that is not there ends the example, so it cannot show an old spelling.
group_commands=(
  "security policy show"
  "security disk show"
  "security firewall apply"
  "security telemetry apply"
  "security dns apply"
  "security lock apply"
  "security usb apply"
  "doctor backup"
)
for cmd in "${group_commands[@]}"; do
  # shellcheck disable=SC2086 # the words of one command
  summary="$(bash "$dot" help $cmd | sed -n "s/^dot $cmd · //p")"
  [[ -n "$summary" ]] || {
    printf 'dot help has no command "%s"\n' "$cmd" >&2
    exit 1
  }
  printf '  dot %-22s %s\n' "$cmd" "$summary"
done

printf '\n--- live output ---\n\n'
bash "$dot" security disk show 2>&1 | sed -n '1,5p' || [[ $? -eq 1 ]] # 1: a finding

printf '\nOpt-in host hardening example complete.\n'
