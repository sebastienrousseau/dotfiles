#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Transactional apply generations: record, list, diff, and atomic verified
# rollback under $XDG_STATE_HOME/dot/generations (P2.20 / WP-N4).
# Sourced by dot CLI commands and tests; inherits set -euo pipefail
# Bash 3.2 compatible.

_dot_gen_root() {
  printf '%s/dot/generations\n' "${XDG_STATE_HOME:-$HOME/.local/state}"
}

_dot_gen_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

_dot_gen_next_id() {
  local root="$1" max=0 d num
  for d in "$root"/gen-*; do
    [[ -d "$d" ]] || continue
    num="${d##*/gen-}"
    num=$((10#$num))
    if ((num > max)); then max=$num; fi
  done
  printf 'gen-%04d\n' $((max + 1))
}

# dot_gen_record <label> <file...>
dot_gen_record() {
  local label="$1"
  shift
  local root gen_id gdir idx=0 f sum
  root="$(_dot_gen_root)"
  mkdir -p "$root"
  gen_id="$(_dot_gen_next_id "$root")"
  gdir="$root/$gen_id"
  mkdir -p "$gdir/files"
  : >"$gdir/manifest.tsv"
  for f in "$@"; do
    [[ -f "$f" ]] || continue
    idx=$((idx + 1))
    sum="$(_dot_gen_sha256 "$f")"
    cp -p "$f" "$gdir/files/$idx"
    printf '%d\t%s\t%s\n' "$idx" "$sum" "$f" >>"$gdir/manifest.tsv"
  done
  printf 'label=%s\ncreated_utc=%s\n' "$label" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$gdir/meta.env"
  ln -sfn "$gen_id" "$root/current"
  printf '%s\n' "$gen_id"
}

# dot_gen_list: list all recorded generations, marking current with '*'.
dot_gen_list() {
  local root cur="" d id mark
  root="$(_dot_gen_root)"
  [[ -d "$root" ]] || return 0
  [[ -L "$root/current" ]] && cur="$(readlink "$root/current")"
  for d in "$root"/gen-*; do
    [[ -d "$d" ]] || continue
    id="${d##*/}"
    mark=" "
    [[ "$id" == "$cur" ]] && mark="*"
    printf '%s %s\n' "$mark" "$id"
  done
}

# dot_gen_diff <gen_id>: report live files that differ from <gen_id>.
dot_gen_diff() {
  local gen_id="$1" root gdir idx sum path cur_sum
  root="$(_dot_gen_root)"
  gdir="$root/$gen_id"
  [[ -f "$gdir/manifest.tsv" ]] || return 1
  while IFS=$'\t' read -r idx sum path; do
    [[ -n "$path" ]] || continue
    if [[ ! -f "$path" ]]; then
      printf 'missing\t%s\n' "$path"
    else
      cur_sum="$(_dot_gen_sha256 "$path")"
      if [[ "$cur_sum" != "$sum" ]]; then
        printf 'modified\t%s\n' "$path"
      fi
    fi
  done <"$gdir/manifest.tsv"
}

# dot_gen_rollback <gen_id>: atomically restore every file in <gen_id> and
# verify its SHA-256 digest matches the manifest.
dot_gen_rollback() {
  local gen_id="$1" root gdir idx sum path snap tmp
  root="$(_dot_gen_root)"
  gdir="$root/$gen_id"
  [[ -f "$gdir/manifest.tsv" ]] || return 1
  while IFS=$'\t' read -r idx sum path; do
    [[ -n "$path" ]] || continue
    snap="$gdir/files/$idx"
    [[ -f "$snap" ]] || return 1
    mkdir -p "$(dirname "$path")"
    tmp="$(umask 077 && mktemp "$(dirname "$path")/.dot-gen-restore.XXXXXX")"
    cp -p "$snap" "$tmp"
    mv -f "$tmp" "$path"
    [[ "$(_dot_gen_sha256 "$path")" == "$sum" ]] || return 1
  done <"$gdir/manifest.tsv"
  ln -sfn "$gen_id" "$root/current"
}
