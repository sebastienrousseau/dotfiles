#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by install/lib/provision.sh and plugins/doctor/libexec/diagnose/toolchain.sh; inherits
# set -euo pipefail.
#
# How far `install.sh --provision` is. It hands over a working shell by a
# deadline and lets what is left install in the background, so the installer
# (install/lib/provision.sh), `dot doctor` and drill A1 all ask here.
#
# State, under ${XDG_STATE_HOME:-$HOME/.local/state}/dot/provision:
#   hashes  "<script> <sha256>" of each script's last successful run
#   plan    the scripts the latest run has to run, one per line
#   status  "<script> <exit status|skipped>" of each one it is done with
#   run     "<PID> <when that process started>" of the latest run
#   result  that run's exit status, once it has ended
#   log     what it printed

[[ "${_DOT_PROVISION_STATE_LOADED:-0}" == "1" ]] && return 0
_DOT_PROVISION_STATE_LOADED=1

# provision_state_dir — print the folder where a setup in the background notes how far it is.
provision_state_dir() {
  printf '%s/dot/provision' "${XDG_STATE_HOME:-$HOME/.local/state}"
}

# provision_born <pid>: when that process started, in the system's own words.
# With it a PID that another process got after a reboot is told apart.
# Linux: field 22 of /proc/<pid>/stat, counted after the name, which can hold
# spaces. ps computes the time there, and it can change by a second.
provision_born() {
  local stat="${_PROVISION_ROOT:-}/proc/$1/stat"
  if [[ -r "$stat" ]]; then
    sed 's/.*) //' "$stat" 2>/dev/null | awk '{ print $20 }'
  else
    # Its own spacing (macOS's ps ends the line with some) would not survive
    # being written to the run file and read back.
    LC_ALL=C TZ=UTC ps -o lstart= -p "$1" 2>/dev/null | awk '{ $1 = $1; print }'
  fi
}

# provision_running <state>: whether the latest run is still going.
provision_running() {
  local pid="" born=""
  [[ ! -e "$1/result" && -r "$1/run" ]] || return 1
  read -r pid born <"$1/run" || true
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null || return 1
  [[ "$(provision_born "$pid")" == "$born" ]]
}

# provision_left <state>: the scripts the latest run has not finished, as
# "ai-cli-tools, fonts"; nothing when it has done them all.
provision_left() {
  [[ -r "$1/plan" ]] || return 0
  awk -v status="$1/status" '
    BEGIN { while ((getline line < status) > 0) { split(line, f, " "); done[f[1]] = 1 } }
    !($1 in done) {
      gsub(/^run_(onchange|once)_([0-9]+-|install_)|\.sh(\.tmpl)?$/, "", $1)
      out = out (out == "" ? "" : ", ") $1
    }
    END { if (out != "") print out }' "$1/plan"
}

# provision_failed <state>: the scripts that failed in the latest run, named
# the same way.
provision_failed() {
  [[ -r "$1/status" ]] || return 0
  awk '$2 != "0" && $2 != "skipped" {
      gsub(/^run_(onchange|once)_([0-9]+-|install_)|\.sh(\.tmpl)?$/, "", $1)
      out = out (out == "" ? "" : ", ") $1 " (exit " $2 ")"
    }
    END { if (out != "") print out }' "$1/status"
}
