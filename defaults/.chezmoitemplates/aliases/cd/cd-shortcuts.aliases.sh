# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# CD Navigation - Parent Directory and Common Location Shortcuts

# Parent Directory Shortcuts
alias -- -='cd -'                             # Go to the previous directory
alias ..='cd_with_history ..'                 # Go up one level
alias ...='cd_with_history ../..'             # Go up two levels
alias ....='cd_with_history ../../..'         # Go up three levels
alias .....='cd_with_history ../../../..'     # Go up four levels
alias ......='cd_with_history ../../../../..' # Go up five levels

# Home and Frequently Used Directories
# Only create aliases for directories that exist
_cd_work_aliases() {
  [[ -d "${APP_DIR}" ]] && alias app='cd_with_history "${APP_DIR}"'    # Applications
  [[ -d "${CODE_DIR}" ]] && alias cod='cd_with_history "${CODE_DIR}"'  # Code
  [[ -d "${DESK_DIR}" ]] && alias dsk='cd_with_history "${DESK_DIR}"'  # Desktop
  [[ -d "${DOCS_DIR}" ]] && alias doc='cd_with_history "${DOCS_DIR}"'  # Documents
  [[ -d "${DOTF_DIR}" ]] && alias dotf='cd_with_history "${DOTF_DIR}"' # Dotfiles
  [[ -d "${DOTF_DIR}" ]] && alias dotd='cd_with_history "${DOTF_DIR}"' # The same
  [[ -d "${DOWN_DIR}" ]] && alias dwn='cd_with_history "${DOWN_DIR}"'  # Downloads
  [[ -d "${HOME_DIR}" ]] && alias hom='cd_with_history "${HOME_DIR}"'  # Home Directory
  return 0
}

_cd_media_aliases() {
  [[ -d "${MUSIC_DIR}" ]] && alias mus='cd_with_history "${MUSIC_DIR}"' # Music
  [[ -d "${PICS_DIR}" ]] && alias pic='cd_with_history "${PICS_DIR}"'   # Pictures
  [[ -d "${VIDS_DIR}" ]] && alias vid='cd_with_history "${VIDS_DIR}"'   # Videos
  return 0
}

# System Directories
_cd_system_aliases() {
  [[ -d "/etc" ]] && alias etc="cd_with_history /etc" # System configuration
  [[ -d "/var" ]] && alias var="cd_with_history /var" # Variable data
  [[ -d "/tmp" ]] && alias tmp="cd_with_history /tmp" # Temporary files
  [[ -d "/usr" ]] && alias usr="cd_with_history /usr" # User programs
  return 0
}

_cd_work_aliases
_cd_media_aliases
_cd_system_aliases
