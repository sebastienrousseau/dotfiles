# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Description:
#   backup is a utility that creates timestamped backups of files and directories.
#   It can automatically compress large backups and maintains a configurable
#   backup history.
#
# Usage:
#   backup [--max-size SIZE] [--keep N] <file_or_directory> [<file_or_directory> ...]
#
# Arguments:
#   <file_or_directory>     One or more file or directory paths to back up.
#
# Options:
#   --max-size SIZE         Maximum uncompressed backup size before compression.
#                           Uses 'M' for megabytes, 'K' for kilobytes, or no suffix
#                           for bytes. Default is '100M' (100 megabytes).
#
#   --keep N                Number of most recent backups to keep. Older backups
#                           are removed. Default is 5.
#
# Notes:
#   - Backups are stored in a 'backups' directory in the current working directory.
#     Adjust the BACKUP_DIR variable if needed.
#   - The script creates a timestamped tar archive for the backup.
#   - If the tar archive exceeds --max-size, it will be compressed with gzip.
################################################################################

# Convert a --max-size value to bytes for comparison
convert_size_to_bytes() {
  local size_str="$1"
  local num="${size_str//[!0-9]/}"
  local unit
  unit=$(echo "${size_str}" | sed 's/[0-9]//g' | tr '[:upper:]' '[:lower:]')

  case "$unit" in
    m) echo $((num * 1024 * 1024)) ;;
    k) echo $((num * 1024)) ;;
    "") echo "${num}" ;; # No unit means bytes
    *)
      echo "[ERROR] Invalid unit in --max-size. Use M for megabytes, K for kilobytes, or no unit for bytes." >&2
      return 1
      ;;
  esac
}

# _backup_parse_options <args>: read the options into backup's MAX_SIZE and
# KEEP (bash's and zsh's dynamic scope), and count the arguments they take in
# used. The first non-option starts the files.
_backup_parse_options() {
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --max-size | --keep)
        if [[ "$#" -lt 2 ]]; then
          echo "[ERROR] $1 requires a value" >&2
          return 1
        fi
        if [[ "$1" == "--keep" ]]; then KEEP="$2"; else MAX_SIZE="$2"; fi
        used=$((used + 2))
        shift 2
        ;;
      -*)
        echo "[ERROR] Unknown option: $1" >&2
        return 1
        ;;
      *) return 0 ;;
    esac
  done
}

# _backup_compress <tar>: gzip an archive larger than backup's MAX_SIZE.
_backup_compress() {
  local tar_path="$1" max_bytes file_size
  max_bytes=$(convert_size_to_bytes "$MAX_SIZE") || return 1
  # Get file size in bytes using wc -c
  file_size=$(wc -c <"${tar_path}")

  if ((file_size <= max_bytes)); then
    echo "[INFO] No compression required."
    return 0
  fi
  if ! gzip "${tar_path}"; then
    echo "[ERROR] Failed to compress the backup." >&2
    return 1
  fi
  echo "[INFO] Backup exceeded ${MAX_SIZE}. Compressed to '${tar_path}.gz'."
}

# _backup_prune: remove all but the newest KEEP backups in BACKUP_DIR
# (portable: avoids word-splitting on filenames with spaces).
_backup_prune() {
  local found old_backup
  local -a backups=()
  while IFS= read -r -d '' found; do
    backups+=("$found")
  done < <(find "${BACKUP_DIR}" -maxdepth 1 -name 'backup_*.tar*' -print0 2>/dev/null | sort -zr)

  ((${#backups[@]} > KEEP)) || return 0
  for old_backup in "${backups[@]:$KEEP}"; do
    if rm -f "$old_backup"; then
      echo "[INFO] Removed old backup '$old_backup'."
    else
      echo "[ERROR] Failed to remove old backup '$old_backup'." >&2
    fi
  done
}

backup() {
  # Default configuration
  local BACKUP_DIR="${BACKUP_DIR:-./backups}"
  local MAX_SIZE="100M" # Default max size before compression
  local KEEP=5          # Default number of backups to keep
  local used=0 tar_path

  _backup_parse_options "$@" || return 1
  shift "$used"

  # Ensure at least one file or directory is provided
  if [[ "$#" -lt 1 ]]; then
    echo "[ERROR] Please provide at least one file or directory to back up." >&2
    return 1
  fi

  # Create backup directory if it doesn't exist
  if [[ ! -d "$BACKUP_DIR" ]]; then
    mkdir -p "$BACKUP_DIR"
  fi

  tar_path="${BACKUP_DIR}/backup_$(date +"%Y%m%d_%H%M%S").tar"
  if ! tar cf "${tar_path}" "$@"; then
    echo "[ERROR] Failed to create the backup archive." >&2
    return 1
  fi
  echo "[INFO] Created backup archive '${tar_path}'."

  _backup_compress "${tar_path}" || return 1
  _backup_prune
  echo "[INFO] Backup completed successfully. Current backups stored in '${BACKUP_DIR}'."
}
