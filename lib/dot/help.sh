#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by bin/dot after lib/dot/names.sh; inherits set -euo pipefail.
#
# `dot help` from the command table (ADR-020, N0.4): the overview groups
# the domains as schemas/cli/domains.json does, `dot help all` lists every
# spelling, and `dot help <spelling>` (or `dot <spelling> --help`) shows one
# domain, object or command with its flags. All of it comes from
# lib/dot/data/commands.txt, so help cannot drift from the manifests.
# `dot help --json` prints lib/dot/data/commands.json, the same names as one
# catalog for agents and tools.

# _dot_upper TEXT: TEXT in capitals, in _UP, without a fork (bash 3.2 has
# no ${var^^}; a `tr` per group heading cost a fork each, P13).
_dot_upper() {
  local lower=abcdefghijklmnopqrstuvwxyz upper=ABCDEFGHIJKLMNOPQRSTUVWXYZ c i head
  _UP=""
  for ((i = 0; i < ${#1}; i++)); do
    c="${1:i:1}"
    head="${lower%%"$c"*}"
    [[ "$head" == "$lower" ]] || c="${upper:${#head}:1}"
    _UP+="$c"
  done
}

# _dot_help_groups: stdin has a line "group|its domains" for each group; print
# them with the summaries that _dot_help_overview left in _dot_dom_<domain>.
_dot_help_groups() {
  local group domains d v
  while IFS='|' read -r group domains; do
    [[ -n "$group" ]] || continue
    _dot_upper "$group"
    printf '\n%s\n' "$_UP"
    for d in $domains; do
      v="_dot_dom_$d"
      [[ -z "${!v:-}" ]] || printf '  %-10s %s\n' "$d" "${!v}"
    done
  done
}

# _dot_help_overview: the domains by group, the shortcuts and the built-ins.
# One pass over the table collects the groups, domain summaries and
# shortcuts (P13: a lookup per domain rescanned the whole table).
_dot_help_overview() {
  local rec key a b c v groups="" shortcuts=""
  _dot_table_load
  while IFS='|' read -r rec key a b c; do
    case "$rec" in
      run | leg) break ;; # no names from here on
      grp) groups+="$a|$b"$'\n' ;;
      dom) printf -v "_dot_dom_$key" '%s' "$c" ;;
      alias)
        [[ "$a" == shortcut ]] || continue
        printf -v v '  %-10s dot %s\n' "$key" "$b"
        shortcuts+="$v"
        ;;
    esac
  done <<<"$_DOT_TABLE"
  printf 'dot · manage this machine, its shell, its agents and its configuration\n\n'
  printf 'Usage: dot <domain> [object] <verb> [args]\n'
  _dot_help_groups <<<"$groups"
  printf '\nSHORTCUTS\n%s' "$shortcuts"
  printf '\nRun %s for its commands, %s for every command,\n' "'dot help <domain>'" "'dot help all'"
  printf '%s to search, %s for the catalog. Version %s.\n' "'dot help <term>'" "'dot help --json'" "${VERSION:-}"
}

# _dot_help_planned_line KEY ROUTE SUMMARY: one command's help line; a
# planned one (no route yet) only under `dot help --all`
# (_DOT_HELP_PLANNED=1, D12), else counted in _DOT_HIDDEN.
_dot_help_planned_line() {
  if [[ -n "$2" ]]; then
    printf '  dot %-28s %s\n' "$1" "$3"
  elif [[ "${_DOT_HELP_PLANNED:-0}" == 1 ]]; then
    printf '  dot %-28s %s  (planned)\n' "$1" "$3"
  else
    _DOT_HIDDEN=$((_DOT_HIDDEN + 1))
  fi
}

# _dot_help_hidden_note: say how many planned commands were left out.
_dot_help_hidden_note() {
  ((_DOT_HIDDEN == 0)) || printf "\n  %d planned, not built yet: 'dot help --all' lists them\n" "$_DOT_HIDDEN"
}

# _dot_help_all: every built spelling, by domain; `dot help --all` sets
# _DOT_HELP_PLANNED=1 to add the planned ones.
_dot_help_all() {
  local rec key a b c domain=""
  _DOT_HIDDEN=0
  _dot_table_load
  while IFS='|' read -r rec key a b c; do
    [[ "$rec" != run && "$rec" != leg ]] || break # no names from here on
    [[ "$rec" == cmd ]] || continue
    if [[ "${key%% *}" != "$domain" ]]; then
      printf '%sdot %s\n' "${domain:+$'\n'}" "${key%% *}"
      domain="${key%% *}"
    fi
    _dot_help_planned_line "$key" "$a" "$c"
  done <<<"$_DOT_TABLE"
  _dot_help_hidden_note
}

# _dot_domain_section DOMAIN: the table from the domain's record to the next
# domain's, in _SECTION. The table has all of a domain's commands there, and
# reading only those lines costs a third less than reading every line.
_dot_domain_section() {
  # Bytes will do: in UTF-8 bash converts the whole table for each cut.
  local LC_ALL=C before
  _dot_table_load
  before=${_DOT_TABLE%%$'\n'"dom|$1|"*}
  _SECTION=${_DOT_TABLE:${#before}+1}
  _SECTION=${_SECTION%%$'\n'"dom|"*}
}

# _dot_domain_help PREFIX: a domain's (or an object's) commands; a domain
# that has none is run by its name alone.
_dot_domain_help() {
  local rec key a b c alone=""
  _DOT_HIDDEN=0
  _dot_domain_section "${1%% *}"
  while IFS='|' read -r rec key a b c; do
    case "$rec" in
      dom | obj)
        [[ "$rec|$a" != "dom|tui" ]] || alone="opens its screen."
        [[ "$key" == "$1" ]] && printf 'dot %s · %s\n\n' "$key" "$c"
        ;;
      cmd) [[ "$key" != "$1 "* ]] || _dot_help_planned_line "$key" "$a" "$c" ;;
    esac
  done <<<"$_SECTION"
  [[ "$_SECTION" == *$'\n'"cmd|$1 "* ]] || alone="runs it; it has no other command."
  [[ -z "$alone" || "$1" == *" "* ]] || printf "\n  'dot %s' alone %s\n" "$1" "$alone"
  _dot_help_entry_words "$1"
  _dot_help_hidden_note
  return 0
}

# _dot_help_entry_words DOMAIN: the words that the domain's entry runs besides
# its commands, such as `dot theme toggle`; nothing for most domains.
_dot_help_entry_words() {
  local words
  _dot_record ent "$1" || return 0
  words="${_REC%%|*}"
  [[ -n "$words" ]] || return 0
  echo
  printf 'Also: dot %s %s\n' "$1" "$(printf '%s' "${words% help}" | sed 's/ /, /g')" |
    fold -s -w 74 | sed 's/^/  /; s/ *$//'
  [[ " $words " != *" help "* ]] || printf "  'dot %s help' says what each does.\n" "$1"
}

# _dot_command_flags SPELLING: a line for each of its flags, which are together
# in the table. Reading on from the first costs a tenth of reading every line.
_dot_command_flags() {
  local LC_ALL=C before rest rec key a b c d
  before=${_DOT_TABLE%%$'\n'"flag|$1|"*}
  rest=${_DOT_TABLE:${#before}+1}
  while IFS='|' read -r rec key a b c d; do
    [[ "$rec" == flag && "$key" == "$1" ]] || return 0
    printf '  --%-27s %s\n' "$a${b:+, -$b}${c:+ <$c>}" "$d"
  done <<<"$rest"
}

# _dot_command_help SPELLING: one command: its usage line, when the manifest
# has one, its effect and its flags.
_dot_command_help() {
  local legacy effect summary
  _dot_record cmd "$1" || return 1
  legacy="${_REC%%|*}" summary="${_REC##*|}" effect="${_REC#*|}" effect="${effect%%|*}"
  printf 'dot %s · %s\n\n' "$1" "$summary"
  ! _dot_record usage "$1" || printf 'Usage: dot %s %s\n\n' "$1" "$_REC"
  printf '  %-10s %s\n' effect "$effect"
  [[ -n "$legacy" ]] || printf '  %-10s planned, not built yet\n' state
  _dot_command_flags "$1"
  ! _dot_record pass "$1" || case "${_REC%%|*}" in
    options) printf '\n  An option that is not listed here goes to the program that does the work.\n' ;;
    words) printf '\n  Everything after the first word is passed on as you wrote it, options too.\n' ;;
  esac
}

# _dot_help_spelling WORD...: help for the longest leading run of WORDs that
# is a domain, object or command (a shortcut first becomes its target);
# false when none is.
_dot_help_spelling() {
  local n key
  if _dot_record alias "${1:-}" && [[ "${_REC%%|*}" == shortcut ]]; then
    key="${_REC#*|}"
    printf 'dot %s is short for dot %s\n\n' "$1" "${key%%|*}"
    # shellcheck disable=SC2086 # the target is words
    set -- ${key%%|*} "${@:2}"
  fi
  for ((n = $#; n >= 1; n--)); do
    key="${*:1:n}"
    if _dot_command_help "$key"; then
      return 0
    elif _dot_record obj "$key" || _dot_record dom "$key"; then
      _dot_domain_help "$key"
      return 0
    fi
  done
  return 1
}

# _dot_help_part_off TERM: say so when it is a part that is switched off.
_dot_help_part_off() {
  [[ "${_DOT_PARTS_OFF:-}" == *" $1 "* ]] || return 1
  printf "dot %s is switched off; 'dot cli install %s --yes' brings it back\n" "$1" "$1"
}

# _dot_help_found KIND KEY B C: the line of one record that was found.
_dot_help_found() {
  case "$1" in
    cmd*) printf '  dot %-28s %s\n' "$2" "$4" ;;
    "alias shortcut") printf '  dot %-28s short for dot %s\n' "$2" "$3" ;;
    "alias removed") printf '  dot %-28s removed; use dot %s\n' "$2" "$3" ;;
    *) printf '  dot %-28s now dot %s%s\n' "$2" "$3" "${4:+, until $4}" ;;
  esac
}

# _dot_help_search TERM: commands whose spelling or summary contains TERM,
# and old names that do, with their new spelling (they still run until
# their release); false when nothing matches.
_dot_help_search() {
  local rec key a b c found=1 restore
  _dot_table_load
  ! _dot_help_part_off "$1" || return 0
  restore="$(shopt -p nocasematch)"
  shopt -s nocasematch
  while IFS='|' read -r rec key a b c; do
    case "$rec" in
      run | leg) break ;; # no names from here on
      cmd) [[ "$key $c" == *"$1"* ]] || continue ;;
      alias) [[ "$key" == *"$1"* ]] || continue ;;
      *) continue ;;
    esac
    found=0
    _dot_help_found "$rec $a" "$key" "$b" "$c"
  done <<<"$_DOT_TABLE"
  eval "$restore"
  return "$found"
}
