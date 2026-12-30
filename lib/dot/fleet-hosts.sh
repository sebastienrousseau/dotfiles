#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by the fleet and ai plugins (through $DOT_SDK); inherits
# set -euo pipefail. Bash 3.2 compatible.
# The fleet's hosts (~/.config/dotfiles/fleet.toml, or
# $DOTFILES_FLEET_HOSTS) and the one way to reach them:
#
#   [hosts.laptop]
#   ssh = "user@laptop.local"
#   profile = "workstation"
#
# fleet_hosts prints one record per host; fleet_host_check refuses a name
# or target that is not plain before any connection opens; fleet_ssh runs
# a command on one host, non-interactively.

[[ "${_DOT_FLEET_HOSTS_LOADED:-0}" == "1" ]] && return 0
_DOT_FLEET_HOSTS_LOADED=1

# fleet_hosts_file: the hosts file's path.
fleet_hosts_file() {
  printf '%s\n' "${DOTFILES_FLEET_HOSTS:-$HOME/.config/dotfiles/fleet.toml}"
}

# fleet_hosts: one "<name>\t<ssh-target>\t<profile>" line per host, in
# file order; nothing when there is no hosts file.
fleet_hosts() {
  local f
  f="$(fleet_hosts_file)"
  [[ -f "$f" ]] || return 0
  awk '
    BEGIN { name = ""; ssh = ""; profile = "" }
    /^\[hosts\./ {
      if (name != "") { printf "%s\t%s\t%s\n", name, ssh, profile }
      gsub(/[\[\]]/, "", $0); sub(/^hosts\./, "", $0); name = $0
      ssh = ""; profile = ""
      next
    }
    /^ssh[[:space:]]*=/    { sub(/^ssh[[:space:]]*=[[:space:]]*/, ""); gsub(/"/, ""); ssh = $0; next }
    /^profile[[:space:]]*=/ { sub(/^profile[[:space:]]*=[[:space:]]*/, ""); gsub(/"/, ""); profile = $0; next }
    END {
      if (name != "") { printf "%s\t%s\t%s\n", name, ssh, profile }
    }
  ' "$f"
}

# fleet_host_check NAME TARGET: 0 when both are plain; else 1, with why on
# stdout. A name becomes a file name, so [a-zA-Z0-9._-] with no leading
# '.'; a target is user@host:port characters only, never a leading '-'
# (ssh would read it as an option) and no shell metacharacter.
fleet_host_check() {
  if [[ ! "$1" =~ ^[a-zA-Z0-9._-]+$ || "$1" == .* ]]; then
    printf "invalid host name — only [a-zA-Z0-9._-] allowed, no leading '.'\n"
    return 1
  fi
  if [[ ! "$2" =~ ^[a-zA-Z0-9._@:+/-]+$ || "$2" == -* ]]; then
    printf "invalid ssh target (%s) — only [a-zA-Z0-9._@:+/-] allowed, no leading '-'\n" "$2"
    return 1
  fi
}

# Is the dot on PATH ours, and not Graphviz's? Ours answers "dot <version>", and
# before 0.2.570 with a banner that names the dotfiles. For sh, and with no
# single quote and no backslash in it: it is sent between single quotes.
# shellcheck disable=SC2016 # the host's sh expands it
_FLEET_DOT_THERE='case "$(dot --version </dev/null 2>/dev/null)" in "dot "[0-9]* | *otfiles*) ;; *) other="$(command -v dot)";'
# shellcheck disable=SC2016 # as above
_FLEET_DOT_THERE+=' echo "dot is not installed on this host${other:+: $other is another program}" >&2; exit 1 ;; esac'

# fleet_ssh TARGET COMMAND: run COMMAND on TARGET with no prompt (batch
# mode), giving up on a host that does not answer in 10 s. First contact
# trusts the host's key (accept-new); dot fleet apply --verify-hosts
# refuses that. Stdin is the caller's.
#
# The host's login shell (sh, bash, zsh or fish) gets COMMAND as it is, after
# export PATH="$HOME/.local/bin:$PATH", where the host's dot is: a bash with no
# terminal does not set that itself. For a COMMAND that starts with dot,
# _FLEET_DOT_THERE goes between the two, and without a dot of ours there the
# status is 127.
fleet_ssh() {
  local before='export PATH="$HOME/.local/bin:$PATH"; '
  [[ "$2" != "dot "* ]] || before+="sh -c '$_FLEET_DOT_THERE' || exit 127; "
  ssh -o BatchMode=yes -o ConnectTimeout="${DOT_FLEET_CONNECT_TIMEOUT:-10}" \
    -o ServerAliveInterval=15 -o ServerAliveCountMax=3 \
    -o StrictHostKeyChecking=accept-new \
    -- "$1" "$before$2"
}

# fleet_agents NAME: the agents host NAME runs, space-separated: its own
# `agents = [...]`, else the file's top-level one; nothing when neither
# says. Returns 1, with why on stdout, for a name that is not a plain id.
fleet_agents() {
  local list a
  local -a names=()
  list="$(awk -v host="$1" '
    function names(line) {
      sub(/^[^=]*=[[:space:]]*\[/, "", line); sub(/\][[:space:]]*$/, "", line)
      gsub(/[",]/, " ", line); return line
    }
    /^\[/ { section = $0; next }
    /^agents[[:space:]]*=/ {
      if (section == "") top = names($0)
      else if (section == "[hosts." host "]") own = names($0)
    }
    END { print (own != "" ? own : top) }
  ' "$(fleet_hosts_file)" 2>/dev/null)"
  read -r -a names <<<"$list"
  for a in ${names[@]+"${names[@]}"}; do
    [[ "$a" =~ ^[a-z][a-z0-9-]{0,31}$ ]] || {
      printf 'invalid agent name (%s) in %s\n' "$a" "$(fleet_hosts_file)"
      return 1
    }
  done
  printf '%s\n' "${names[*]+${names[*]}}"
}
