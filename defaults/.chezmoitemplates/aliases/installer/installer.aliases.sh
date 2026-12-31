# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Installer & Teleport Aliases

# Run the local installer (self-update/bootstrap)
alias dot-install='bash "${DOTFILES_DIR:-$HOME/.dotfiles}/install.sh"'

# Teleport config to a remote host
# Usage: dot-teleport user@host
alias telegram='bash "${DOTFILES_DIR:-$HOME/.dotfiles}/plugins/fleet/libexec/teleport.sh"'
alias dot-teleport='telegram'
