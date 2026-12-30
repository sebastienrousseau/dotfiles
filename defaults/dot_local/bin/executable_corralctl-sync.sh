#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

# Scheduled corralctl sync of sebastienrousseau repos into ~/Code, and of
# the organisations this machine names: CORRAL_SYNC_ORGS="org1 org2" in
# ~/.config/corral-sync.env, unset by default.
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

# extra_orgs: CORRAL_SYNC_ORGS from the env file. Read in a subshell, because
# the file also holds a Gitea token that corralctl has no use for.
extra_orgs() (
  env_file="$HOME/.config/corral-sync.env"
  [[ -r "$env_file" ]] || exit 0
  set +u
  # shellcheck source=/dev/null
  . "$env_file" >/dev/null
  printf '%s' "${CORRAL_SYNC_ORGS:-}"
)

# git_setting <key> <value>: one git setting for this run and what it starts;
# no file is changed.
git_setting() {
  local n="${GIT_CONFIG_COUNT:-0}"
  export "GIT_CONFIG_KEY_$n=$1" "GIT_CONFIG_VALUE_$n=$2" GIT_CONFIG_COUNT="$((n + 1))"
}

# use_https: fetch GitHub's SSH remotes over HTTPS, as the account gh is
# signed in to. An SSH key that asks before it signs (Secretive, a hardware
# key) gets no answer at night: 28 repositories failed that way in one run.
# Without a signed-in gh nothing changes, and SSH is used as before.
use_https() {
  export GIT_TERMINAL_PROMPT=0 # nobody is there to type a password
  gh auth status --hostname github.com >/dev/null 2>&1 || {
    echo "gh is not signed in: using each repository's own address"
    return 0
  }
  git_setting url.https://github.com/.insteadOf git@github.com:
  git_setting url.https://github.com/.insteadOf ssh://git@github.com/
  git_setting credential.https://github.com.helper "" # not the helpers set elsewhere
  git_setting credential.https://github.com.helper "!gh auth git-credential"
}

code=0 errors=0 synced=0

# sync_owner <owner> [flags...]: sync one owner and add its result to the
# run's. A failure is counted, not returned, so the next owner still runs.
sync_owner() {
  local out rc=0
  # Forks are left out: a nightly re-clone of every fork brought back ~11 GB
  # that had been deleted on purpose. Clone a fork by hand when it is needed.
  out="$(corralctl "$@" -c 8 --include-forks=false 2>&1)" || rc=$?
  printf '%s\n' "$out"
  [[ $rc -eq 0 ]] || {
    echo "corralctl $1: exit $rc"
    code=$rc
  }
  errors=$((errors + $(printf '%s\n' "$out" | grep -c '✗ \[ERROR\]' || true)))
  synced=$((synced + $(printf '%s\n' "$out" | grep -c '✓ \[SYNC\]' || true)))
}

# update_standards: copy the newest released standards to ~/Code, now that
# their repository is up to date. Only there: a checkout of the dotfiles
# follows its own branch, and files changed in it would stop its next sync. A
# file edited by hand is kept, which is no failure: every new shell says so.
update_standards() {
  command -v standards-sync >/dev/null 2>&1 || return 0
  STANDARDS_TARGETS="$HOME/Code" standards-sync --push --quiet || echo "standards: not all of ~/Code is up to date"
}

{
  echo "===== corralctl sync started $(ts) ====="
  use_https
  sync_owner "$OWNER"
  # An organisation gets a directory of its own, ~/Code/<org>, on the first
  # run too: without --layout, corralctl files it among $OWNER's clones or
  # refuses until that directory holds some.
  for org in $(extra_orgs || true); do
    sync_owner "$org" --layout by-owner
  done
  update_standards
  echo "----- finished $(ts): exit=$code synced=$synced errors=$errors -----"
} >>"$LOG" 2>&1

# Notify only on failure (non-zero exit or any per-repo error).
if [[ "$code" -ne 0 || "$errors" -gt 0 ]]; then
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
