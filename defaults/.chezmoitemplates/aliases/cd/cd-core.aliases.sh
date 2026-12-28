# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# CD Navigation - Core Functions (cd_with_history, mkcd)
[[ -n "${_CD_CORE_LOADED:-}" ]] && :
_CD_CORE_LOADED=1

# Build the ls command based on configuration
LS_CMD="ls -lh"

if [[ "${SHOW_HIDDEN_FILES}" == "true" ]]; then
  LS_CMD="${LS_CMD} -a"
fi

if [[ "${ENABLE_COLOR_OUTPUT}" == "true" && -n "${LS_COLOR_OPT}" ]]; then
  LS_CMD="${LS_CMD} ${LS_COLOR_OPT}"
fi

# Only add group directories option if it's supported and enabled
if [[ "${ENABLE_DIR_GROUPING}" == "true" && -n "${LS_GROUP_DIRS}" ]]; then
  LS_CMD="${LS_CMD} ${LS_GROUP_DIRS}"
fi

# _cd_follow_bookmark: when cd_with_history's dest names a bookmark, replace
# it with the bookmark's directory.
_cd_follow_bookmark() {
  [[ -f "${BOOKMARK_FILE}" ]] || return 0
  local bookmark_dest
  bookmark_dest=$(grep "^${dest}:" "${BOOKMARK_FILE}" | cut -d':' -f2)
  if [[ -n "${bookmark_dest}" ]]; then
    dest="${bookmark_dest}"
  fi
}

# _cd_can_enter <directory>: says why not when it cannot be entered.
_cd_can_enter() {
  local problem
  if [[ ! -d "$1" ]]; then
    problem="not found"
  elif [[ ! -r "$1" ]]; then
    problem="is not readable"
  elif [[ ! -x "$1" ]]; then
    problem="is not accessible"
  else
    return 0
  fi
  echo "Error: Directory '$1' ${problem}"
  return 1
}

# _cd_remember_pwd <destination>: put the directory being left at the head of
# RECENT_DIRS, unless it is there already or is the destination.
_cd_remember_pwd() {
  local recent
  [[ "${PWD}" != "$1" ]] || return 0
  for recent in "${RECENT_DIRS[@]}"; do
    [[ "${recent}" != "${PWD}" ]] || return 0
  done
  RECENT_DIRS=("${PWD}" "${RECENT_DIRS[@]}")
  # Limit array size
  if [[ ${#RECENT_DIRS[@]} -gt ${MAX_RECENT_DIRS} ]]; then
    RECENT_DIRS=("${RECENT_DIRS[@]:0:${MAX_RECENT_DIRS}}")
  fi
}

# _cd_auto_list: list the directory just entered, if enabled and not large.
_cd_auto_list() {
  [[ "${AUTO_LIST_AFTER_CD}" == "true" ]] || return 0
  local item_count
  local -a _ls_args=(-lh)
  item_count=$(count_dir_items "${PWD}")
  if [[ ${item_count} -ge ${LARGE_DIR_THRESHOLD} ]]; then
    echo "Directory contains ${item_count} items. Skipping automatic listing."
    echo "Use 'ls' to list contents."
    return 0
  fi
  [[ "${SHOW_HIDDEN_FILES}" == "true" ]] && _ls_args+=(-a)
  [[ -n "${LS_COLOR_OPT}" && "${ENABLE_COLOR_OUTPUT}" == "true" ]] && _ls_args+=("${LS_COLOR_OPT}")
  [[ -n "${LS_GROUP_DIRS}" && "${ENABLE_DIR_GROUPING}" == "true" ]] && _ls_args+=("${LS_GROUP_DIRS}")
  ls "${_ls_args[@]}"
}

# Enhanced cd function with directory history tracking
cd_with_history() {
  local dest="${1:-$HOME}"
  _cd_follow_bookmark
  _cd_can_enter "${dest}" || return 1
  _cd_remember_pwd "${dest}"

  builtin cd "${dest}" 2>/dev/null || return 1

  # Save last working directory
  safe_write_file "${LAST_DIR_FILE}" "${PWD}"
  _cd_auto_list
}

# Create directory and navigate to it
mkcd() {
  if [[ -z "$1" ]]; then
    echo "Usage: mkcd <directory_name>"
    return 1
  fi

  mkdir -p "$1" || {
    echo "Error: Failed to create directory '$1'"
    return 1
  }

  cd_with_history "$1"
}
