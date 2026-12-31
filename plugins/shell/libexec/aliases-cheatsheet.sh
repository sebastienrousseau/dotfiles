#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/utils.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/utils.sh"

src_dir="$(require_source_dir)"
manifest="$src_dir/plugins/shell/libexec/aliases-manifest.sh"
if [[ ! -x "$manifest" ]]; then
  echo "Alias manifest not found: $manifest" >&2
  exit 1
fi

cat <<'HEADER'
# Alias Cheatsheet

Auto-generated from alias manifest.

## Core shortcuts
HEADER

# Core list we care about (preserve ordering).
core_aliases=(c q e h _ i l ll la lr lra lt lta a d)

tmp_manifest="$(umask 077 && mktemp)"
trap 'rm -f "$tmp_manifest"' EXIT
bash "$manifest" "$src_dir" >"$tmp_manifest"

# pick_alias NAME [FOLDER...]: what NAME stands for, in REPLY: the first one
# from the first FOLDER that defines it, else the first of all.
pick_alias() {
  local name="$1" folder row
  shift
  for folder in "$@" ""; do
    while IFS= read -r row; do
      [[ "$row" == "$name"$'\t'* ]] || continue
      row="${row#*$'\t'}" REPLY="${row%%$'\t'*}"
      row="${row#*$'\t'}"
      [[ -z "$REPLY" || "${row%%$'\t'*}" != *"$folder"* ]] || return 0
    done <"$tmp_manifest"
  done
  REPLY=""
}

for a in "${core_aliases[@]}"; do
  case "$a" in
    a)
      pick_alias "$a" "/ai/"
      ;;
    d)
      pick_alias "$a" "/system/" "/configuration/" "/docker/"
      ;;
    *)
      pick_alias "$a"
      ;;
  esac
  if [[ -n "$REPLY" ]]; then
    printf '%s\n' "- \`$a\` $REPLY"
  fi
done

cat <<'FOOTER'

## Notes

- Regenerate: `dot shell alias export`
- Apply changes: `chezmoi apply`
FOOTER
