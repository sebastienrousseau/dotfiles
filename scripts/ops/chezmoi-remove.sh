#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

# shellcheck source=../../lib/dot/ui.sh
source "${BASH_SOURCE[0]%/*}/../../lib/dot/ui.sh"

if [[ $# -lt 1 ]]; then
  echo "Usage: dot config remove <path> [--source] [--dry-run]" >&2
  exit 64 # usage error (ADR-020 N10)
fi

remove_source=0
preview=0
args=()
paths=()

for arg in "$@"; do
  case "$arg" in
    --source)
      remove_source=1
      ;;
    --dry-run)
      args+=("--dry-run")
      preview=1
      ;;
    *)
      paths+=("$arg")
      ;;
  esac
done

if [[ ${#paths[@]} -eq 0 ]]; then
  echo "No path provided." >&2
  exit 1
fi

# shellcheck disable=SC1091
if [[ $remove_source -eq 0 ]]; then
  args+=("--keep-source")
fi

printf "About to run: chezmoi remove %s %s\n" "${args[*]:-}" "${paths[*]}"
if [[ $preview -eq 0 ]] && ! ui_confirm "Proceed?" n; then
  echo "Aborted."
  exit 1
fi

chezmoi remove ${args[@]+"${args[@]}"} "${paths[@]}"
