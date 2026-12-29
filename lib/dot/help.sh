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

# _dot_help_overview: the domains by group, the shortcuts and the built-ins.
# One pass over the table collects the groups, domain summaries and
# shortcuts (P13: a lookup per domain rescanned the whole table).
_dot_help_overview() {
  local rec key a b c d v groups="" shortcuts=""
  _dot_table_load
  while IFS='|' read -r rec key a b c; do
    case "$rec" in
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
  while IFS='|' read -r a b; do
    [[ -n "$a" ]] || continue
    _dot_upper "$a"
    printf '\n%s\n' "$_UP"
    for d in $b; do
      v="_dot_dom_$d"
      [[ -z "${!v:-}" ]] || printf '  %-10s %s\n' "$d" "${!v}"
    done
  done <<<"$groups"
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
  before="${_DOT_TABLE%%$'\n'"dom|$1|"*}"
  _SECTION="${_DOT_TABLE:${#before}+1}"
  _SECTION="${_SECTION%%$'\n'"dom|"*}"
}

# _dot_domain_help PREFIX: a domain's (or an object's) commands; a domain
# that has none is run by its name alone.
_dot_domain_help() {
  local rec key a b c
  _DOT_HIDDEN=0
  _dot_domain_section "${1%% *}"
  while IFS='|' read -r rec key a b c; do
    case "$rec" in
      dom | obj) [[ "$key" == "$1" ]] && printf 'dot %s · %s\n\n' "$key" "$c" ;;
      cmd) [[ "$key" != "$1 "* ]] || _dot_help_planned_line "$key" "$a" "$c" ;;
    esac
  done <<<"$_SECTION"
  [[ "$_SECTION" == *$'\n'"cmd|$1 "* ]] || printf "  'dot %s' alone runs it; it has no other command.\n" "$1"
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

# _dot_command_help SPELLING: one command: its usage line, when the manifest
# has one, its effect and its flags.
_dot_command_help() {
  local rec key a b c d legacy effect summary
  _dot_record cmd "$1" || return 1
  legacy="${_REC%%|*}" summary="${_REC##*|}" effect="${_REC#*|}" effect="${effect%%|*}"
  printf 'dot %s · %s\n\n' "$1" "$summary"
  ! _dot_record usage "$1" || printf 'Usage: dot %s %s\n\n' "$1" "$_REC"
  printf '  %-10s %s\n' effect "$effect"
  [[ -n "$legacy" ]] || printf '  %-10s planned, not built yet\n' state
  while IFS='|' read -r rec key a b c d; do
    [[ "$rec" == flag && "$key" == "$1" ]] || continue
    printf '  --%-27s %s\n' "$a${b:+, -$b}${c:+ <$c>}" "$d"
  done <<<"$_DOT_TABLE"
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

# _dot_help_search TERM: commands whose spelling or summary contains TERM,
# and old names that do, with their new spelling (they still run until
# their release); false when nothing matches.
_dot_help_search() {
  local rec key a b c found=1 restore
  restore="$(shopt -p nocasematch)"
  shopt -s nocasematch
  _dot_table_load
  while IFS='|' read -r rec key a b c; do
    if [[ "$rec" == cmd && "$key $c" == *"$1"* ]]; then
      printf '  dot %-28s %s\n' "$key" "$c"
    elif [[ "$rec" == alias && "$key" == *"$1"* && "$a" == shortcut ]]; then
      printf '  dot %-28s short for dot %s\n' "$key" "$b"
    elif [[ "$rec" == alias && "$key" == *"$1"* ]]; then
      case "$a" in
        removed) printf '  dot %-28s removed; use dot %s\n' "$key" "$b" ;;
        *) printf '  dot %-28s now dot %s%s\n' "$key" "$b" "${c:+, until $c}" ;;
      esac
    else
      continue
    fi
    found=0
  done <<<"$_DOT_TABLE"
  eval "$restore"
  return "$found"
}

# _dot_help_about WORD: what the tables of the built-ins say about WORD, in
# _ABOUT and _EXAMPLES; both empty when they do not know it.
_dot_help_about() {
  local name summary rest data="$_DOT_SRC/lib/dot/data"
  _ABOUT="" _EXAMPLES=""
  while IFS='|' read -r name summary rest; do
    [[ "$name" == "$1" ]] || continue
    _ABOUT="$summary" _EXAMPLES="${rest%%|*}"
    break
  done <"$data/help-details.txt"
  [[ -z "$_ABOUT" ]] || return 0
  while IFS='|' read -r _ name rest; do
    [[ "$name" == "$1" ]] || continue
    _ABOUT="${rest%%|*}"
    return 0
  done <"$data/help-specs.txt"
}

# _dot_help_word WORD: `dot help WORD` for a word that is no spelling in the
# command table: a built-in's summary, or a search for WORD.
_dot_help_word() {
  local word="$1" example
  [[ "$word" != version && "$word" != -V ]] || word="--version"
  _dot_help_about "$word"
  if [[ -z "$_ABOUT" ]]; then
    # Not a command name: search for it (N8, `dot help <term>`).
    ! _dot_help_search "$1" || exit 0
    _dot_usage "no help topic or command matches '$1'" "dot help [<domain>|all|<term>]"
  fi
  ui_dot_banner "Reference"
  ui_header "dot $1"
  echo ""
  ui_info "Summary" "$_ABOUT"
  [[ -n "$_EXAMPLES" ]] || return 0
  echo ""
  ui_section "Examples"
  while IFS= read -r example; do
    [[ -z "$example" ]] || ui_cmd "$example" ""
  done < <(printf '%b\n' "$_EXAMPLES")
}
