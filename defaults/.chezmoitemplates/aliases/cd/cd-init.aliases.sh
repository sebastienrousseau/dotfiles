# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# CD Navigation - Initialization

# Consistent Shorthand Aliases
# Keep `cd` override opt-in to avoid surprising behavior in scripts/sessions.
if [[ "${DOTFILES_ENABLE_CD_ALIAS:-0}" == "1" ]]; then
  alias cd='cd_with_history' # Override default cd command
else
  alias cdh='cd_with_history' # Explicit enhanced cd helper
fi
mcd() { mkdir -p "$1" && cd "$1"; } # Create and enter directory

# Bookmark management
alias bm='bm add'               # Create bookmark
alias bmu='bm update'           # Update bookmark
alias bmr='bm remove'           # Remove bookmark
alias bml='bm list'             # List bookmarks
bmg() { cd "$(bm goto "$1")"; } # Go to bookmark (requires shell cd)

# Navigation shortcuts
alias dh='dirhistory' # Show directory history
alias pr='proj'       # Navigate to project root
alias ld='lwd'        # Return to last directory
