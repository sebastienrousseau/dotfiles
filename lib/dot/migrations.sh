#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Numbered run-once migration framework with state markers and rollback
# (P2.6 / WP-X2).
# Sourced by dot CLI commands and tests; inherits set -euo pipefail
# Bash 3.2 compatible.

_dot_mig_state_dir() {
  printf '%s/dot/migrations\n' "${XDG_STATE_HOME:-$HOME/.local/state}"
}

# dot_migrate_apply <migrations_dir>: run numbered scripts (`up`) once in order.
dot_migrate_apply() {
  local mdir="${1:-}" sdir script name marker
  [[ -d "$mdir" ]] || return 1
  sdir="$(_dot_mig_state_dir)"
  mkdir -p "$sdir"
  for script in "$mdir"/[0-9][0-9][0-9]-*.sh; do
    [[ -f "$script" ]] || continue
    name="${script##*/}"
    name="${name%.sh}"
    marker="$sdir/$name.done"
    [[ -f "$marker" ]] && continue
    bash "$script" up || return 1
    printf '%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$marker"
  done
  return 0
}

# dot_migrate_status <migrations_dir>: list applied and pending migrations.
dot_migrate_status() {
  local mdir="${1:-}" sdir script name state
  [[ -d "$mdir" ]] || return 1
  sdir="$(_dot_mig_state_dir)"
  for script in "$mdir"/[0-9][0-9][0-9]-*.sh; do
    [[ -f "$script" ]] || continue
    name="${script##*/}"
    name="${name%.sh}"
    state="pending"
    [[ -f "$sdir/$name.done" ]] && state="applied"
    printf '%s\t%s\n' "$state" "$name"
  done
  return 0
}

# dot_migrate_rollback <migrations_dir> <migration_name>: run `down` and clear marker.
dot_migrate_rollback() {
  local mdir="${1:-}" name="${2:-}" sdir script marker
  [[ -d "$mdir" && -n "$name" ]] || return 1
  sdir="$(_dot_mig_state_dir)"
  script="$mdir/$name.sh"
  marker="$sdir/$name.done"
  [[ -f "$script" && -f "$marker" ]] || return 1
  bash "$script" down || return 1
  rm -f "$marker"
  return 0
}
