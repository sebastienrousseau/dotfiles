#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Sourced by parts.sh; inherits set -euo pipefail.
#
# For a part of dot that is not here: it is fetched from the release of its own
# repository. lib/dot/parts.sha256 names the one file for it, so nothing else is
# ever installed, and the folder is there whole or not at all.

# shellcheck source=../../../lib/dot/verified-download.sh disable=SC1091
source "$SDK/verified-download.sh"
PARTS_HOME="$(cd "$SCRIPT_DIR/../.." && pwd)"

# part_pin NAME: "<sha256>  <address>" of its archive; 1 when there is none.
part_pin() {
  awk -v name="$1" '
    length($1) == 64 && $2 ~ /^https:/ {
      file = $2; sub(/.*\//, "", file)
      if (index(file, "dot-" name "-") == 1) { print; found = 1; exit }
    }
    END { exit !found }' "$SDK/parts.sha256" 2>/dev/null
}

# part_is_whole FOLDER NAME: what was unpacked is that part, and only files.
part_is_whole() {
  [[ -f "$1/dot-plugin.toml" && -f "$1/commands.txt" && -f "$1/dot-$2" ]] || return 1
  grep -qx "name = \"$2\"" "$1/dot-plugin.toml" || return 1
  [[ -z "$(find "$1" ! -type f ! -type d | head -n 1)" ]]
}

# part_fetch NAME PIN: download, check, unpack and put it beside the others.
part_fetch() (
  url="${2##* }"
  work="$(mktemp -d "$PARTS_HOME/.fetch.XXXXXX")" || exit 1
  trap 'rm -rf "${work:?}"' EXIT
  _dot_fetch "$url" "$work/archive" || {
    ui_err "$1" "$url could not be downloaded; nothing changed"
    exit 1
  }
  _dot_asset_verified "$work/archive" "${2%% *}" 104857600 "$url" "${url##*/}" || exit 1
  mkdir "$work/part"
  if ! tar -xzf "$work/archive" -C "$work/part" 2>/dev/null || ! part_is_whole "$work/part" "$1"; then
    ui_err "$1" "${url##*/} does not hold this part; nothing changed"
    exit 1
  fi
  mv "$work/part" "${PARTS_HOME:?}/$1"
)

# parts_install_missing: NAME is a part, and it is not here.
parts_install_missing() {
  local pin
  if ! pin="$(part_pin "$NAME")"; then
    ui_err "$NAME" "is a part of dot, but this version names no file for it; update dot"
    return 1
  elif [[ -e "$PARTS_HOME/$NAME" ]]; then
    ui_err "$NAME" "$PARTS_HOME/$NAME is there and is not that part; move it away first"
    return 1
  elif [[ ! -w "$PARTS_HOME" ]]; then
    ui_err "$NAME" "dot is in a folder that you cannot write; install the package dot-$NAME of your system"
    return 1
  fi
  ui_info "Install" "dot $NAME, from ${pin##* }"
  if [[ "$YES" != 1 ]]; then
    ui_info "Preview only" "rerun with --yes to install it"
    return 0
  fi
  part_fetch "$NAME" "$pin" || return 1
  ui_ok "$NAME" "is installed; 'dot help $NAME' shows its commands"
}
