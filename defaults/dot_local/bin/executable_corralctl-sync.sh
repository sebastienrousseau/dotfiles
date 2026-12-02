#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

# Scheduled corralctl sync of sebastienrousseau repos into ~/Code.
# Invoked by the launchd agent com.sebastienrousseau.corralctl (daily 00:00).
# Logs every run; posts a macOS notification only when a run has failures.

# The mise shims directory has to lead here, and this is the one place shims
# are the right answer. launchd starts this with a bare environment and never
# runs `mise activate`, so the tool directories an interactive shell gets do
# not exist — a shim is how a non-interactive context reaches a mise-managed
# binary at all.
#
# Without it this script had been failing every night since at least
# 2026-08-15: `corralctl: command not found`, exit 127, synced=0, silently,
# because the notification only fires on *reported* errors and a 127 never
# gets that far. corralctl lives only under mise, so neither /opt/homebrew/bin
# nor ~/.local/bin could ever have resolved it.
export PATH="$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

OWNER="sebastienrousseau"
LOG="$HOME/Library/Logs/corralctl.log"

ts() { date '+%Y-%m-%d %H:%M:%S'; }

{
  echo "===== corralctl sync started $(ts) ====="
  set +e
  # Forks are left out: a nightly re-clone of every fork brought back ~11 GB
  # that had been deleted on purpose. Clone a fork by hand when it is needed.
  out="$(corralctl "$OWNER" -c 8 --include-forks=false 2>&1)"
  code=$?
  set -e
  printf '%s\n' "$out"
  errors="$(printf '%s\n' "$out" | grep -c '✗ \[ERROR\]' || true)"
  synced="$(printf '%s\n' "$out" | grep -c '✓ \[SYNC\]' || true)"
  echo "----- finished $(ts): exit=$code synced=$synced errors=$errors -----"
} >>"$LOG" 2>&1

# Notify only on failure (non-zero exit or any per-repo error).
if [[ "$code" -ne 0 || "${errors:-0}" -gt 0 ]]; then
  # The text goes in as arguments, so a quote in $HOME cannot end the string.
  /usr/bin/osascript -e 'on run argv' \
    -e 'display notification (item 1 of argv) with title "corralctl sync failed" sound name "Basso"' \
    -e 'end run' "${errors} error(s), exit ${code}. See ${LOG}" || true
fi

# Self-trim: cap the log at ~1 MB by keeping the last 2000 lines.
if [[ -f "$LOG" && "$(wc -c <"$LOG")" -gt 1048576 ]]; then
  tail -n 2000 "$LOG" >"$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

exit 0
