#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Alias/Command Conflicts Report
# Usage: dot doctor conflict list

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"

ui_init

src_dir="$(dot_source_tree_or_say "$(cd "$SCRIPT_DIR/../../.." && pwd)")"
# _read_manifest: every alias of the dotfiles in tmp_manifest, or say why not.
_read_manifest() {
  local manifest="$src_dir/plugins/shell/libexec/aliases-manifest.sh"
  if [[ ! -x "$manifest" ]]; then
    ui_err "Alias manifest" "not found: $manifest"
    exit 1
  fi
  bash "$manifest" "$src_dir" >"$tmp_manifest"
}

tmp_manifest=$(umask 077 && mktemp)
trap 'rm -f "$tmp_manifest"' EXIT
_read_manifest

ui_header "Alias & Command Conflicts"

ui_section "Duplicate alias definitions"

# _branches FILE FIRST LAST: an else or elif stands between the two lines, so
# only one of the definitions is ever made.
_branches() {
  [[ -r "$1" ]] && grep -Eq '^[[:space:]]*(else|elif)([[:space:]]|$)' <<<"$(sed -n "$2,$3p" "$1")"
}

# _real_dupes: the names with two different values, both of which are set.
_real_dupes() {
  local name value file line last="" last_value="" last_file="" last_line=""
  while IFS=$'\t' read -r name value file line; do
    if [[ "$name" == "$last" && "$value" != "$last_value" ]] &&
      ! { [[ "$file" == "$last_file" ]] && _branches "$file" "$last_line" "$line"; }; then
      printf '%s\n' "$name"
    fi
    last="$name" last_value="$value" last_file="$file" last_line="$line"
  done < <(sort -t $'\t' -k1,1 -k3,3 -k4,4n "$tmp_manifest") | sort -u
}

dupes=$(_real_dupes)
if [[ -z "$dupes" ]]; then
  ui_ok "Aliases" "No duplicate alias names"
else
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    ui_warn "Alias" "${name} defined multiple times"
    awk -F$'\t' -v k="$name" '$1==k {printf "  - %s (%s:%s)\n", $2, $3, $4}' "$tmp_manifest"
  done <<<"$dupes"
fi

ui_section "Alias shadows real commands"
shadow_found=false
while IFS=$'\t' read -r name value _; do
  if command -v "$name" >/dev/null 2>&1; then
    shadow_found=true
    ui_warn "Shadow" "${name} -> ${value} (also command)"
  fi
done <"$tmp_manifest"

if ! $shadow_found; then
  ui_ok "Shadowing" "No alias shadows detected"
fi

ui_section "Quick actions"
ui_info "List aliases" "dot shell alias list"
ui_info "Regenerate cheatsheet" "dot shell alias export"
