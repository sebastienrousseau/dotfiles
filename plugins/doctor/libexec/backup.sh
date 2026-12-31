#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Create compressed backup of home directory.
##
## Archives the home directory (excluding cache, trash and the folder of the
## backups themselves) to a timestamped .tgz file that only you can read.
## Supports custom source and destination directories via environment
## variables.
##
## # Usage
## dot doctor backup
## DOTFILES_BACKUP_DIR=/mnt/backup dot doctor backup
##
## # Dependencies
## - tar: Archive creation
##
## # Environment Variables
## | Variable | Default | Description |
## |----------|---------|-------------|
## | DOTFILES_BACKUP_DIR | ~/.backups | Backup destination |
## | DOTFILES_BACKUP_SRC | ~/ | Source directory |
##
## # Platform Notes
## - macOS: Uses BSD tar
## - Linux: Uses GNU tar
## - WSL: Backup stored in Linux filesystem for performance
##
## # Security
## Does not encrypt backups. Use age/gpg for sensitive data.
##
## # Idempotency
## Creates new timestamped backup on each run.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/whole-file.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/whole-file.sh"

# _backup_is_inside FOLDER PATH: whether PATH lies below FOLDER.
_backup_is_inside() {
  [[ "$2" == "${1%/}/"?* ]]
}

# _backup_left_out SRC DIR: the folders that a backup of SRC in DIR leaves
# out, one a line: caches, the bin, and DIR, or each backup would hold all the
# ones before it.
_backup_left_out() {
  local home
  home="$(cd "$HOME" && pwd -P)" || return 1
  printf '%s\n' "$home/.cache" "$home/.local/share/Trash"
  ! _backup_is_inside "$1" "$2" || printf '%s\n' "$2"
}

# _backup_archive SRC DIR: the archive, on stdout. GNU tar ends with 1 when
# a file changed while it was read, which in a home in use one always does:
# the archive is whole, and that is said. bsdtar ends with 1 for any fault.
_backup_archive() {
  local path rc=0 args=()
  while IFS= read -r path; do
    args+=("--exclude=$(printf '%s' "$path" | sed 's/[][*?\\]/\\&/g')")
  done < <(_backup_left_out "$1" "$2")
  tar "${args[@]}" -czf - "$1" || rc=$?
  if [[ "$rc" == 1 && "$(tar --version 2>/dev/null)" == *"GNU tar"* ]]; then
    ui_warn "Some files changed" "while they were read; the backup has them as they were" >&2
    rc=0
  fi
  return "$rc"
}

# _backup_write SRC DIR FILE: save SRC as FILE, and say so.
_backup_write() {
  local out="$3" rc=0
  dot_write_whole "$out" _backup_archive "$1" "$2" || rc=$?
  case "$rc" in
    0) ui_ok "Backup written" "$out" ;;
    2) ui_err "Backup failed" "$out is there already: run it again" ;;
    *) ui_err "Backup failed" "nothing was kept" ;;
  esac
  [[ "$rc" == 0 ]]
}

_backup_main() {
  local src dir
  ui_init
  ui_header "Backup"
  # Real paths: tar would save a home that is a link as the link alone.
  src="$(cd "${DOTFILES_BACKUP_SRC:-$HOME}" && pwd -P)" ||
    { ui_err "Backup failed" "no folder ${DOTFILES_BACKUP_SRC:-$HOME}" && return 1; }
  dir="${DOTFILES_BACKUP_DIR:-$HOME/.backups}"
  mkdir -p "$dir" && dir="$(cd "$dir" && pwd -P)" || return 1
  if [[ "$dir" == "$src" ]]; then
    ui_err "Backup failed" "$dir is the folder to save: set DOTFILES_BACKUP_DIR to another"
    return 1
  fi
  _backup_write "$src" "$dir" "$dir/dotfiles-backup-$(date +%Y%m%d-%H%M%S).tgz"
}

# Sourced (by tests), only the functions are defined.
[[ "${BASH_SOURCE[0]}" != "$0" ]] || _backup_main
