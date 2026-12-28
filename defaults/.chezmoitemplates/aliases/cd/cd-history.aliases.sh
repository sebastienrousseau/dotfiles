# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# CD Navigation - Directory History
[[ -n "${_CD_HISTORY_LOADED:-}" ]] && :
_CD_HISTORY_LOADED=1

# Directory history navigation. The numbers are counted here and used as an
# offset: an index would start at 0 in bash and at 1 in zsh.
dirhistory() {
  if [[ ${#RECENT_DIRS[@]} -eq 0 ]]; then
    echo "No directory history found."
    return 0
  fi

  local dir num i=0
  echo "Recent directories:"
  for dir in "${RECENT_DIRS[@]}"; do
    # Highlight current directory
    if [[ "$dir" == "${PWD}" ]]; then
      echo "$i: $dir (current)"
    else
      echo "$i: $dir"
    fi
    i=$((i + 1))
  done

  echo ""
  printf 'Enter number to navigate (or any other key to cancel): '
  read -r num

  if [[ "$num" =~ ^(0|[1-9][0-9]*)$ && "$num" -lt "$i" ]]; then
    cd_with_history "${RECENT_DIRS[@]:$num:1}"
  fi
}
