#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Keep no log longer than PRIVACY.md says (D22): `dot system clean --logs`,
# the maintenance job, and once a day at the end of `dot config apply`.
set -euo pipefail
umask 077 # a log that is written again stays private

LOG_DIR="${HOME}/.local/share"
LOG_FILE="${LOG_DIR}/dotfiles.log"
MAX_SIZE_BYTES=$((1024 * 1024))
ROTATIONS=3

# shift_copy N: copy N of the installer log becomes copy N+1, gzipped.
shift_copy() {
  local from="${LOG_FILE}.$1" to="${LOG_FILE}.$(($1 + 1))"
  if [[ -f "$from.gz" ]]; then
    mv "$from.gz" "$to.gz"
  elif [[ -f "$from" ]]; then
    mv "$from" "$to"
    gzip -f "$to"
  fi
}

# rotate_installer_log: the installer's log, ~/.local/share/dotfiles.log,
# rotates by size, keeping ROTATIONS gzipped copies.
rotate_installer_log() {
  local i
  [[ -f "${LOG_FILE}" && "$(wc -c <"${LOG_FILE}" | tr -d ' ')" -ge "${MAX_SIZE_BYTES}" ]] || return 0
  for ((i = ROTATIONS; i >= 1; i--)); do shift_copy "$i"; done
  mv "${LOG_FILE}" "${LOG_FILE}.1"
  gzip -f "${LOG_FILE}.1"
  : >"${LOG_FILE}"
}

# trim_job_logs: what the jobs that launchd runs print. Their lines carry no
# date, so a file over MAX_SIZE_BYTES keeps its last quarter. It is written in
# place, because the job that prints to it has it open.
trim_job_logs() {
  local file rest
  for file in "$HOME/Library/Logs/dot-theme-auto.log" "$HOME/Library/Logs/ollama.launchd.log"; do
    [[ -f "$file" && "$(wc -c <"$file" | tr -d ' ')" -ge "$MAX_SIZE_BYTES" ]] || continue
    rest="$(mktemp "${TMPDIR:-/tmp}/dot-log.XXXXXX")" || return 1
    tail -c "$((MAX_SIZE_BYTES / 4))" "$file" | sed 1d >"$rest"
    cat "$rest" >"$file"
    rm -f "$rest"
  done
}

# prune_audit_logs: the records of what was done and spent keep
# DOT_AUDIT_RETENTION_DAYS (90) days: the AI gateway's usage log and the ones
# it set aside, the security audit, pushes that skipped the audit, the fleet's
# drift history, and the checkpoints of agent runs.
prune_audit_logs() {
  local state="${XDG_STATE_HOME:-$HOME/.local/state}/dot" days="${DOT_AUDIT_RETENTION_DAYS:-90}" file
  dot_log_prune_dated "$days" "$state"/ai/serve/usage*.jsonl "$state"/security/*.log \
    "$state/fleet/drift-history.jsonl" || return 1
  # A log the gateway set aside gets no new lines: once empty, it goes.
  for file in "$state"/ai/serve/usage-*.jsonl; do
    [[ ! -f "$file" || -s "$file" ]] || rm -f "$file"
  done
  [[ ! -d "$(dot_agent_checkpoint_dir)" ]] ||
    find "$(dot_agent_checkpoint_dir)" -maxdepth 1 -type f -name '*.json' -mtime "+$days" -exec rm -f {} +
}

# The log.v1 logs ($XDG_STATE_HOME/dot/<domain>/log.jsonl) keep
# DOT_LOG_RETENTION_DAYS (30) days of records.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=../../../lib/dot/log.sh
source "$ROOT/lib/dot/log.sh"
# A prune that fails (no usable date) still lets the installer log rotate;
# the step then reports the failure.
rc=0
dot_log_prune || rc=1
prune_audit_logs || rc=1
rotate_installer_log
trim_job_logs || rc=1
exit "$rc"
