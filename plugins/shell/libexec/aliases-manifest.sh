#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Emit alias manifest as TSV:
# name<TAB>value<TAB>file<TAB>line

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: aliases-manifest.sh [chezmoi-source-dir]

Emit alias definitions as tab-separated rows:
  name<TAB>value<TAB>file<TAB>line
EOF
}

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"

# Descend into the chezmoi source subdir (per `.chezmoiroot`) if
# present — post-Phase-4b (v0.2.503) the aliases + functions trees
# live under `defaults/.chezmoitemplates/`, not at the repo root.
# See `resolve_chezmoi_source_dir` in lib/dot/utils.sh.
resolve_chezmoi_source_dir() {
  local root="$1"
  if [[ -f "$root/.chezmoiroot" ]]; then
    local sub
    sub="$(head -1 "$root/.chezmoiroot" | tr -d '[:space:]')"
    if [[ -n "$sub" && -d "$root/$sub" ]]; then
      printf "%s\n" "$root/$sub"
      return
    fi
  fi
  printf "%s\n" "$root"
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  -*)
    printf 'Unknown option: %s\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac

src_root="${1:-}"
[[ -n "$src_root" ]] || src_root="$(dot_source_tree_or_say "$(cd "$SCRIPT_DIR/../../.." && pwd)")"
src_dir="$(resolve_chezmoi_source_dir "$src_root")"

tab=$'\t'
alias_pattern='^[[:space:]]*alias[[:space:]]+[A-Za-z0-9_.:-]+='
conditional_alias_pattern='^[[:space:]]*[^#"'\'']*&&[[:space:]]*alias[[:space:]]+[A-Za-z0-9_.:-]+='
search_paths=(
  "$src_dir/.chezmoitemplates/aliases"
  "$src_dir/.chezmoitemplates/functions"
)

# The value ends where the shell ends it: a comment after it is no part of it.
comment="^([^$tab]*$tab('[^']*'|\"[^\"]*\"|[^[:space:]'\"]+))[[:space:]]+#[^$tab]*"

# In the order of the files, so that "the first" is the same one each time.
if command -v rg >/dev/null 2>&1; then
  rg --sort path -n -e "$alias_pattern" -e "$conditional_alias_pattern" "${search_paths[@]}"
else
  grep -rEn -e "$alias_pattern" -e "$conditional_alias_pattern" "${search_paths[@]}" | LC_ALL=C sort -t: -k1,1 -k2,2n
fi | sed -E -e 's#^([^:]+):([0-9]+):.*alias[[:space:]]+([A-Za-z0-9_.:-]+)=(.*)$#\3\t\4\t\1\t\2#' -e "s@$comment@\\1@"
