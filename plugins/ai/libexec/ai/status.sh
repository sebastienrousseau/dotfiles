#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by ai.sh; inherits set -euo pipefail
# The rows of `dot ai list`, from the probe cache. It only lists: `dot ai
# install` installs, and `dot ai` starts. Sourced by plugins/ai/libexec/ai.sh.

# _ai_status_rows <entries...>: one row per CLI from the status cache;
# counts the caller's installed and missing.
_ai_status_rows() {
  local entry category name bin desc ver current_category="" row st_installed st_ver
  for entry in "$@"; do
    IFS='|' read -r category _ name bin desc <<<"$entry"
    if [[ "$category" != "$current_category" ]]; then
      echo ""
      ui_section "$category"
      current_category="$category"
    fi
    # One awk over the cache row; no row reads as not installed. Not < <( ): in
    # bash 3.2 its end interrupts the row that is being printed, which is an error.
    row="$(awk -F'\t' -v b="$bin" '$1==b{print $2"\t"$3;exit}' "$AI_STATUS_CACHE_FILE" 2>/dev/null)" || true
    IFS=$'\t' read -r st_installed st_ver <<<"$row"
    if [[ "$st_installed" == "1" ]]; then
      ver="${st_ver:-installed}"
      [[ "$bin" == "claude" ]] && ver="${ver%% *}"
      ui_ok "$name" "$ver — $desc"
      installed=$((installed + 1))
    else
      ui_info "$name" "— $desc (not installed)"
      missing=$((missing + 1))
    fi
  done
}
