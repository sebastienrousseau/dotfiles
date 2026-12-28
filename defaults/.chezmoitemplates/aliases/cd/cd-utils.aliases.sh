# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# CD Navigation - Utility Functions

# Safely create or modify files
safe_write_file() {
  local file="$1"
  local content="$2"
  local mode="${3:-w}" # Default to overwrite mode

  # Create directory if it doesn't exist
  local dir
  dir=$(dirname "${file}")
  if [[ ! -d "${dir}" ]]; then
    mkdir -p "${dir}" 2>/dev/null || {
      echo "Error: Could not create directory ${dir}"
      return 1
    }
  fi

  # Write content to file
  if [[ "${mode}" == "a" ]]; then
    # Append mode
    echo "${content}" >>"${file}" 2>/dev/null
  else
    # Write mode
    echo "${content}" >|"${file}" 2>/dev/null
  fi

  return 0
}

# Count items in directory (for performance optimization)
count_dir_items() {
  local dir="$1"
  local count

  # Use ls and wc instead of find to avoid fd compatibility issues
  if [[ "${SHOW_HIDDEN_FILES}" == "true" ]]; then
    # shellcheck disable=SC2012
    count=$(ls -A "$dir" 2>/dev/null | wc -l | tr -d ' ')
  else
    # shellcheck disable=SC2012
    count=$(ls "$dir" 2>/dev/null | wc -l | tr -d ' ')
  fi

  echo "$count"
}

# RESTORE_LAST_DIR=true: a new shell starts in the last directory. Here, in
# the last of these files to load, because lwd needs the others. Once: not
# again when the file is sourced a second time, nor in a shell inside this one.
if [[ "${RESTORE_LAST_DIR:-false}" == "true" && -z "${DOTFILES_INIT_DONE:-}" ]]; then
  lwd
  export DOTFILES_INIT_DONE=1
fi
