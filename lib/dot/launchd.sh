#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Load and unload a launchd agent of this user, and say what to do when that
# does not work. launchd takes a moment to let go of a job after `bootout`, and
# refuses to load it again until then; without waiting, the agent was gone
# until the next login and nobody was told.
#
# Sourced by the plugins that install a job and by the chezmoi scripts
# run_onchange_after_31, _34 and _36. launchctl comes from DOT_LAUNCHCTL, so tests
# never touch the real agents.
# Inherits set -euo pipefail. Bash 3.2 compatible; defines functions only.

[[ -n "${_DOT_LAUNCHD_LOADED:-}" ]] && return 0
_DOT_LAUNCHD_LOADED=1

## dot_launchctl <args> — launchctl, or the stand-in that DOT_LAUNCHCTL names.
dot_launchctl() { "${DOT_LAUNCHCTL:-launchctl}" "$@"; }

## dot_launchd_has <label> — whether launchd has the job loaded right now.
dot_launchd_has() {
  dot_launchctl print "gui/$(id -u)/$1" >/dev/null 2>&1
}

## dot_launchd_unload <label> — take the job out of launchd and wait until it
## is gone: ask again up to DOT_LAUNCHD_TRIES times, DOT_LAUNCHD_INTERVAL
## seconds apart.
## Exit: 1 when launchd still has it.
dot_launchd_unload() {
  local target i
  target="gui/$(id -u)/$1"
  dot_launchctl bootout "$target" >/dev/null 2>&1 || true
  for ((i = 1; i <= ${DOT_LAUNCHD_TRIES:-10}; i++)); do
    dot_launchd_has "$1" || return 0
    sleep "${DOT_LAUNCHD_INTERVAL:-0.5}"
    dot_launchctl bootout "$target" >/dev/null 2>&1 || true
  done
  ! dot_launchd_has "$1"
}

## dot_launchd_load <label> <plist> — load the job, in place of any copy that
## is loaded. launchd can refuse for a moment, so it is asked up to five times.
## Exit: 1 when it does not load, having said why and what to run.
dot_launchd_load() {
  local domain i said=""
  domain="gui/$(id -u)"
  dot_launchd_unload "$1" || true
  for i in 1 2 3 4 5; do
    said="$(dot_launchctl bootstrap "$domain" "$2" 2>&1)" && return 0
    [[ "$i" == 5 ]] || sleep "${DOT_LAUNCHD_INTERVAL:-0.5}"
  done
  printf '%s is not running: launchd refused it%s.\nIt starts at your next login. To start it now: launchctl bootstrap %s "%s"\n' \
    "$1" "${said:+ (${said##*$'\n'})}" "$domain" "$2" >&2
  return 1
}
