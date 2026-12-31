# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Diagnostics & Self-Healing Aliases

# Health Check
alias dotdoc='bash "${DOTFILES_DIR:-$HOME/.dotfiles}/plugins/doctor/libexec/diagnose.sh"'
alias dot-doctor='dotdoc'

# Detailed Doctor (with debug info)
alias dotdoc-full='bash "${DOTFILES_DIR:-$HOME/.dotfiles}/plugins/doctor/libexec/diagnose.sh" && echo "\n--- Path Info ---" && echo $PATH | tr ":" "\n" | glow -'

if command -v chezmoi &>/dev/null; then
  # Drift Detection
  alias drift='chezmoi verify'
  alias dot-drift='drift'

  # Auto-Repair (Sync)
  alias heal='chezmoi apply --verbose'
  alias dot-heal='heal'

  # Chezmoi workflow helpers
  alias capply='dot apply'
  alias cupdate='dot config update'
  alias cdiff='dot diff'
  alias cdrift='dot doctor drift'
  alias ca='chezmoi apply'
  alias ce='chezmoi edit'
  cdot() {
    cd "$(chezmoi source-path)" || return 1
  }
fi
