#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Lockstep family release preflight driver across dotfiles, dot-top, and
# dotfiles.github.io (P2.3 / WP-R0, ADR-021).
set -euo pipefail

VERSION=""
WORKSPACE=""
MEMBERS="dotfiles dot-top dotfiles.github.io"
DRY_RUN=0

usage() {
  printf 'Usage: family-release.sh --version <X.Y.Z> [--workspace <dir>] [--members "a b c"] [--dry-run]\n'
}

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --version)
        VERSION="${2:-}"
        shift 2
        ;;
      --workspace)
        WORKSPACE="${2:-}"
        shift 2
        ;;
      --members)
        MEMBERS="${2:-}"
        shift 2
        ;;
      --dry-run)
        DRY_RUN=1
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        printf 'family-release: unknown option: %s\n' "$1" >&2
        exit 2
        ;;
    esac
  done
}

_check_member() {
  local dir="$1" name="$2"
  if [[ ! -d "$dir/.git" ]]; then
    printf 'family-release: missing git checkout for %s at %s\n' "$name" "$dir" >&2
    return 1
  fi
  if [[ -n "$(git -C "$dir" status --porcelain)" ]]; then
    printf 'family-release: dirty working tree in %s\n' "$name" >&2
    return 1
  fi
  local sha
  sha="$(git -C "$dir" rev-parse --short HEAD)"
  printf '  ok  %-22s head=%s target=v%s\n' "$name" "$sha" "$VERSION"
}

main() {
  _parse_args "$@"
  if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'family-release: valid --version X.Y.Z is required\n' >&2
    exit 2
  fi
  local root="${WORKSPACE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
  local member failed=0
  printf 'family-release: preflight v%s (dry_run=%d)\n' "$VERSION" "$DRY_RUN"
  for member in $MEMBERS; do
    _check_member "$root/$member" "$member" || failed=$((failed + 1))
  done
  if [[ "$failed" -gt 0 ]]; then
    printf 'family-release: FAIL (%d member(s) not ready)\n' "$failed" >&2
    exit 1
  fi
  printf 'family-release: READY for v%s\n' "$VERSION"
}

main "$@"
