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
mcd() { mkdir -p "$1" && cd "$1" || return; } # Create and enter directory

# Bookmark management. `bm` is an alias for `bm add`, so the others say
# `command bm`: a bare `bm list` would expand to `bm add list`.
alias bm='command bm add'     # Create bookmark
alias bmu='command bm update' # Update bookmark
alias bmr='command bm remove' # Remove bookmark
alias bml='command bm list'   # List bookmarks
# Go to a bookmark. A name nobody saved must fail: `cd ""` succeeds in zsh.
bmg() {
  local target
  target="$(command bm goto "$1")" && [ -n "$target" ] && cd "$target" || return 1
}

# Navigation shortcuts
alias dh='dirhistory' # Show directory history
alias pr='proj'       # Navigate to project root
alias ld='lwd'        # Return to last directory
