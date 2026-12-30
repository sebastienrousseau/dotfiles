# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# CD Navigation - Bookmark Functions

# List all bookmarks
bookmark_list() {
  if [[ -f "${BOOKMARK_FILE}" ]]; then
    echo "Available bookmarks:"
    sed 's/:/\t/' <"${BOOKMARK_FILE}" | column -t
  else
    echo "No bookmarks found."
  fi
}

# _bookmark_valid <name> <directory>: 0 when both can be saved; says why not.
_bookmark_valid() {
  if [[ ! "$1" =~ ^[a-zA-Z0-9_-]+$ ]]; then
    echo "Error: Bookmark name can only contain letters, numbers, underscores and hyphens"
    return 1
  fi
  if [[ ! -d "$2" ]]; then
    echo "Error: Cannot bookmark non-existent directory '$2'"
    return 1
  fi
  if [[ ! -r "$2" ]] || [[ ! -x "$2" ]]; then
    echo "Error: Cannot bookmark inaccessible directory '$2'"
    return 1
  fi
}

# _bookmark_path <directory>: its full path, which holds from anywhere.
_bookmark_path() { (CDPATH='' cd -- "$1" && pwd); }

# _bookmark_known <name>: 0 when the file has it; says so when it has not.
_bookmark_known() {
  if [[ ! -f "${BOOKMARK_FILE}" ]]; then
    echo "No bookmarks found."
    return 1
  fi
  [[ -n "$(_bookmark_dir "$1")" ]]
}

# _bookmark_drop <name> [directory]: the file without the name, or with the
# directory in its place. Not sed: `&` and `|` are letters of a path here.
_bookmark_drop() {
  local lines
  lines="$(NAME="$1" DIR="${2:-}" awk -F: '
    $1 != ENVIRON["NAME"] { print; next }
    ENVIRON["DIR"] != "" { print $1 ":" ENVIRON["DIR"] }' "${BOOKMARK_FILE}")" || return 1
  printf '%s' "${lines:+$lines
}" >|"${BOOKMARK_FILE}"
}

# Create a bookmark
bookmark() {
  if [[ -z "$1" ]]; then
    # Show usage and call the bookmark_list function
    echo "Usage: bookmark <bookmark_name> [directory]"
    bookmark_list
    return 0
  fi

  local name="$1"
  local dir="${2:-$PWD}"
  _bookmark_valid "${name}" "${dir}" || return 1
  dir="$(_bookmark_path "${dir}")" || return 1

  # Create bookmark file if it doesn't exist
  touch "${BOOKMARK_FILE}" 2>/dev/null || {
    echo "Error: Could not create bookmark file"
    return 1
  }

  # Check if bookmark already exists
  if _bookmark_known "${name}"; then
    echo "Bookmark '${name}' already exists. Use 'bookmark_update' to update it."
    return 1
  fi

  # Add bookmark
  safe_write_file "${BOOKMARK_FILE}" "${name}:${dir}" "a" || {
    echo "Error: Failed to write bookmark"
    return 1
  }

  echo "Bookmark '${name}' created for directory '${dir}'"
}

# Update existing bookmark
bookmark_update() {
  if [[ -z "$1" ]]; then
    echo "Usage: bookmark_update <bookmark_name> [directory]"
    return 1
  fi

  local name="$1"
  local dir="${2:-$PWD}"
  _bookmark_valid "${name}" "${dir}" || return 1
  dir="$(_bookmark_path "${dir}")" || return 1

  if ! _bookmark_known "${name}"; then
    echo "Bookmark '${name}' does not exist. Use 'bookmark' to create it."
    return 1
  fi

  _bookmark_drop "${name}" "${dir}" || return 1
  echo "Bookmark '${name}' updated to '${dir}'"
}

# Remove bookmark
bookmark_remove() {
  if [[ -z "$1" ]]; then
    echo "Usage: bookmark_remove <bookmark_name>"
    return 1
  fi

  local name="$1"
  if ! _bookmark_known "${name}"; then
    echo "Bookmark '${name}' does not exist."
    return 1
  fi

  _bookmark_drop "${name}" || return 1
  echo "Bookmark '${name}' removed"
}

# Go to bookmark
goto() {
  if [[ -z "$1" ]]; then
    echo "Usage: goto <bookmark_name>"
    # Just show usage without listing bookmarks to avoid platform-specific issues
    echo "Use 'bml' or 'bookmark_list' to see available bookmarks"
    return 1
  fi

  local name="$1"

  # Check if bookmark file exists
  if [[ ! -f "${BOOKMARK_FILE}" ]]; then
    echo "No bookmarks found."
    return 1
  fi

  # Get bookmark path
  local dir
  dir="$(_bookmark_dir "${name}")"

  if [[ -z "${dir}" ]]; then
    echo "Bookmark '${name}' not found."
    return 1
  fi

  # Validate directory before navigation
  if [[ ! -d "${dir}" ]]; then
    echo "Error: Bookmarked directory '${dir}' no longer exists"
    echo "Please update or remove this bookmark."
    return 1
  fi

  if [[ ! -r "${dir}" ]] || [[ ! -x "${dir}" ]]; then
    echo "Error: Bookmarked directory '${dir}' is inaccessible"
    echo "Please update or remove this bookmark."
    return 1
  fi

  # Navigate to the bookmark
  cd_with_history "${dir}"
}
