#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# Sourced by bin/dot; inherits set -euo pipefail. ADR-020 names (N0.3).
#
# The command table maps each `dot <domain> [object] <verb>` spelling to the
# route that runs it, and lists the shortcuts and the deprecated and removed
# names. It is read once into a string and searched with pattern matching:
# no fork and no per-line loop (bash 3.2).
#
# The table is built from the route fragments (P2.1, ADR-020): each plugin's
# plugins/<domain>/commands.txt and lib/dot/data/groups.txt, merged by
# lib/dot/table-merge.awk into a cache, $XDG_CACHE_HOME/dot/cli/commands.txt.
# The cache's first line is its key (format, version, source tree and the
# fragment list), and it is replaced whole, so a reader never pairs one
# tree's key with another's table. It is rebuilt when the key differs or a
# fragment is newer; release archives date every file 1970, so an upgrade
# is caught by the version in the key, not by mtime. A tree with no
# fragments reads lib/dot/data/commands.txt, the generated merge of the
# bundled fragments, which the build tools read too.
_DOT_TABLE=""
_DOT_TABLE_FORMAT="dot-cli-table/3"

# _dot_table_fragments SRC: set _DOT_FRAGS to SRC's fragments, groups first,
# then the plugins in byte order; false when SRC has none.
_dot_table_fragments() {
  local LC_COLLATE=C f
  _DOT_FRAGS=("$1/lib/dot/data/groups.txt")
  for f in "$1"/plugins/*/commands.txt; do
    [[ -f "$f" ]] && _DOT_FRAGS+=("$f")
  done
  [[ -f "${_DOT_FRAGS[0]}" && ${#_DOT_FRAGS[@]} -gt 1 ]]
}

# _dot_table_cached CACHE KEY: read CACHE into _DOT_TABLE when it was built
# for KEY and no fragment is newer; false otherwise.
_dot_table_cached() {
  local have f
  [[ -f "$1" ]] || return 1
  for f in "${_DOT_FRAGS[@]}"; do
    [[ "$f" -nt "$1" ]] && return 1
  done
  {
    IFS= read -r have || return 1
    [[ "$have" == "$2" ]] || return 1
    IFS= read -r -d '' _DOT_TABLE || true
  } <"$1"
}

# _dot_table_build SRC CACHE KEY: merge the fragments into _DOT_TABLE and,
# where the cache directory is writable and the command is not --help, into
# CACHE (a temporary file moved into place, so a concurrent reader sees the
# old cache or the new one).
# If the merge fails, the generated table stands in, uncached.
_dot_table_build() {
  local tmp
  if ! _DOT_TABLE="$(awk -f "$1/lib/dot/table-merge.awk" "${_DOT_FRAGS[@]}" 2>/dev/null)" || [[ -z "$_DOT_TABLE" ]]; then
    IFS= read -r -d '' _DOT_TABLE <"$1/lib/dot/data/commands.txt" || true
    return 0
  fi
  _DOT_TABLE+=$'\n'
  [[ -z "${_DOT_TABLE_READONLY:-}" ]] || return 0 # --help writes nothing
  mkdir -p "${2%/*}" 2>/dev/null || return 0
  tmp="$2.$$"
  if printf '%s\n%s' "$3" "$_DOT_TABLE" >"$tmp" 2>/dev/null; then
    mv -f "$tmp" "$2" 2>/dev/null || rm -f "$tmp"
  fi
}

# _dot_table_help_mode ARGS...: with -h or --help among ARGS, mark the cache
# read-only: --help is side-effect free. Exported, because some help (dot
# version --help) re-runs bin/dot.
_dot_table_help_mode() {
  local a
  for a in "$@"; do
    [[ "$a" != -h && "$a" != --help ]] || export _DOT_TABLE_READONLY=1
  done
}

_dot_table_load() {
  [[ -z "$_DOT_TABLE" ]] || return 0
  local src="${_DOT_SRC:-.}" cache key
  if _dot_table_fragments "$src"; then
    cache="${XDG_CACHE_HOME:-${HOME:-/nonexistent}/.cache}/dot/cli/commands.txt"
    key="$_DOT_TABLE_FORMAT|${VERSION:-}|$src|${_DOT_FRAGS[*]#"$src"/}"
    _dot_table_cached "$cache" "$key" || _dot_table_build "$src" "$cache" "$key"
  else
    IFS= read -r -d '' _DOT_TABLE <"$src/lib/dot/data/commands.txt" || true
  fi
  _DOT_TABLE=$'\n'"$_DOT_TABLE"
}

# _dot_record TYPE KEY: the fields after `TYPE|KEY|` in _REC; false if none.
# A regex, not ${var#*pat}: bash removes a pattern prefix in quadratic time.
# Keys are lowercase words and flags only, so user input never reaches the
# regex unescaped (a `|` would split the pattern into alternatives).
_dot_record() {
  _REC=""
  [[ "$2" =~ ^[a-z][a-z\ -]*$ ]] || return 1
  _dot_table_load
  # Bytes will do: in UTF-8 bash converts the whole table for each search.
  local LC_ALL=C
  local re=$'\n'"$1\\|$2\\|([^"$'\n'"]*)"
  [[ "$_DOT_TABLE" =~ $re ]] || return 1
  _REC="${BASH_REMATCH[1]}"
}

# _dot_version_ge A B: true when dotted version A is at least B.
_dot_version_ge() {
  local IFS=. i
  # shellcheck disable=SC2206 # split on dots on purpose
  local -a a=($1) b=($2)
  for i in 0 1 2; do
    ((${a[i]:-0} > ${b[i]:-0})) && return 0
    ((${a[i]:-0} < ${b[i]:-0})) && return 1
  done
  return 0
}

# _dot_lookup NAME: what NAME is at the top level. Sets _NAME_KIND to dom,
# shortcut, deprecated, removed or empty, plus _NAME_TARGET and _NAME_UNTIL.
_dot_lookup() {
  _NAME_KIND="" _NAME_TARGET="" _NAME_UNTIL=""
  if _dot_record dom "$1"; then
    _NAME_KIND=dom
  elif _dot_record alias "$1"; then
    _NAME_KIND="${_REC%%|*}"
    _REC="${_REC#*|}"
    _NAME_TARGET="${_REC%%|*}" _NAME_UNTIL="${_REC#*|}"
  fi
}

# _dot_longest TYPE WORD...: the longest run of leading WORDs that is a key of
# a TYPE record with a non-empty first field. Sets _BEST (that field) and
# _BEST_LEN (how many words; 0 when none matched).
_dot_longest() {
  local type="$1" key="" i
  shift
  _BEST="" _BEST_LEN=0
  _dot_table_load
  for ((i = 1; i <= $# && i <= 6; i++)); do
    key="${key:+$key }${!i}"
    [[ "$_DOT_TABLE" == *$'\n'"$type|$key"[\ \|]* ]] || break # no longer key
    if _dot_record "$type" "$key" && [[ -n "${_REC%%|*}" ]]; then
      _BEST="${_REC%%|*}" _BEST_LEN=$i
    fi
  done
  return 0
}

# _dot_built WORD...: the longest built spelling (cmd or run) the words start
# with, in _BEST and _BEST_LEN. When a cmd record wins, _CMD_KEY is its
# spelling and _CMD_EFFECT its effect (N16), which decide its lock (N17).
# _CMD_SPELLED and _CMD_LEN are the longest cmd's even when a run record wins.
_dot_built() {
  local best="" len=0 key="" effect=""
  _CMD_KEY="" _CMD_EFFECT=""
  _dot_longest cmd "$@"
  best="$_BEST" len="$_BEST_LEN"
  if ((len > 0)); then
    key="${*:1:len}"
    _dot_record cmd "$key"
    effect="${_REC#*|}" effect="${effect%%|*}"
  fi
  _dot_longest run "$@"
  _CMD_SPELLED="$key" _CMD_LEN="$len"
  if ((len > _BEST_LEN)); then
    _BEST="$best" _BEST_LEN="$len" _CMD_KEY="$key" _CMD_EFFECT="$effect"
  fi
  return 0
}

# _dot_flag_known COMMAND OPTION: the command's manifest declares the option.
# Sets _FLAG_TAKES to what a value after it is called, empty when it takes none.
_dot_flag_known() {
  local name="${2%%=*}" rows re
  _FLAG_TAKES=""
  case "$name" in -h | --help | -v | --verbose) return 0 ;; esac
  [[ "$name" =~ ^--?[a-z][a-z-]*$ ]] || return 1
  if [[ "$name" == --* ]]; then
    re=$'\n'"flag\|$1\|${name#--}\|[^|]*\|([^|]*)\|"
  else
    re=$'\n'"flag\|$1\|[^|]*\|${name#-}\|([^|]*)\|"
  fi
  if [[ "$_DOT_TABLE" =~ $re ]]; then
    [[ "$2" == *=* ]] || _FLAG_TAKES="${BASH_REMATCH[1]}"
    return 0
  fi
  _dot_record run "$1 $name" # an option that is part of a spelling
}

# _dot_check_options COMMAND ARGS...: refuse, with exit 64 and before anything
# runs, an option the command does not declare: a mistyped --dry-run must not
# run it. What follows `--` is no option. A command that hands its words to
# another program (a pass record) is checked up to its first word.
_dot_check_options() {
  local key="$1" passes=0
  shift
  ! _dot_record pass "$key" || passes=1
  while (($#)); do
    case "$1" in
      --) return 0 ;;
      -?*)
        if ! _dot_flag_known "$key" "$1"; then
          if [[ -n "${DOT_OPTLOG:-}" ]]; then echo "$key|${1%%=*}|$passes" >>"$DOT_OPTLOG"; else
          echo "dot: unknown option '$1' for 'dot $key'; run 'dot help $key'" >&2
          exit 64
          fi
        fi
        [[ -z "$_FLAG_TAKES" ]] || shift
        ;;
      *) ((!passes)) || return 0 ;;
    esac
    shift || return 0
  done
}

# _dot_check_words DOMAIN WORD...: check the options of what _dot_resolve
# chose: a command, spelled out or a default verb, or the domain's own route.
_dot_check_words() {
  local used="$_RUN_USED"
  if [[ -z "$_CMD_SPELLED" ]]; then
    [[ "${2:-}" != -* ]] || _dot_check_options "$@"
    return 0
  fi
  [[ -n "$_CMD_KEY" ]] || used="$_CMD_LEN"
  _dot_check_options "$_CMD_SPELLED" "${@:used+1}"
}

# _dot_lock_domain DOMAIN: set _DOT_LOCK_DOMAIN to DOMAIN when the command
# _dot_built chose is a write or destructive one with no nolock record.
_dot_lock_domain() {
  case "$_CMD_EFFECT" in write | destructive) ;; *) return 0 ;; esac
  _dot_record nolock "$_CMD_KEY" || _DOT_LOCK_DOMAIN="$1"
  return 0
}

# _dot_resolve WORD...: the route that runs `dot WORD...` today. Sets _RUN
# (route and leading arguments) and _RUN_USED (how many WORDs it replaces);
# _RUN stays empty when the spelling is declared but not built yet.
_dot_resolve() {
  local bare="" default=""
  _RUN="" _RUN_USED=0
  if _dot_record dom "$1"; then
    default="${_REC%%|*}" bare="${_REC#*|}" bare="${bare%%|*}"
  fi
  _dot_built "$@"
  if ((_BEST_LEN > 0)); then
    _RUN="$_BEST" _RUN_USED="$_BEST_LEN"
  elif [[ -z "${2:-}" || "${2:-}" == -* ]]; then
    _dot_resolve_bare "$1" "$bare" "$default"
  elif _dot_record obj "$1 $2"; then
    _dot_resolve_object "$@"
  elif [[ -n "$bare" && "$_DOT_TABLE" != *$'\n'"cmd|$1 $2"[\ \|]* ]]; then
    _RUN="$bare" _RUN_USED=1 # an old subcommand of the domain's own route
  fi
  return 0
}

# _dot_resolve_bare DOMAIN ROUTE DEFAULT: the domain word alone runs its own
# route, else its default verb (N5).
_dot_resolve_bare() {
  if [[ -n "$2" ]]; then
    _RUN="$2" _RUN_USED=1
  else
    _dot_built "$1" "$3"
    ((_BEST_LEN == 0)) || _RUN="$_BEST" _RUN_USED=1
  fi
}

# _dot_resolve_object DOMAIN OBJECT [WORD...]: an object with no verb runs
# its default verb; _REC holds the object's record.
_dot_resolve_object() {
  if [[ -z "${3:-}" || "${3:-}" == -* ]]; then
    _dot_built "$1" "$2" "${_REC%%|*}"
    ((_BEST_LEN == 0)) || _RUN="$_BEST" _RUN_USED=2
  fi
}

# _dot_warn_deprecated NAME NEW ARGS: tell the user once per shell session.
# Help (-h, --help) warns without recording it: help writes nothing.
_dot_warn_deprecated() {
  local dir="${XDG_STATE_HOME}/dot/cli/deprecated" seen=""
  local mark="$dir/${PPID:-0}"
  [[ -f "$mark" ]] && seen="$(<"$mark")"
  case $'\n'"$seen"$'\n' in *$'\n'"$1"$'\n'*) return 0 ;; esac
  printf "dot: 'dot %s' is deprecated; use 'dot %s' (it stops working in %s)\n" \
    "$1" "$2" "$_NAME_UNTIL" >&2
  case " $3 " in *" --help "* | *" -h "*) return 0 ;; esac
  # One marker per shell; markers of shells gone since yesterday are pruned.
  find "$dir" -type f -mtime +0 -delete 2>/dev/null || true
  mkdir -p "$dir" 2>/dev/null && printf '%s\n' "$1" >>"$mark" 2>/dev/null
  return 0
}

# _dot_gnu_flags WORD...: GNU flags (N9). -V and --version print one
# parseable line, `dot <version>` (`dot version` keeps the banner), and -v
# is --verbose. Sets _ARGV.
_dot_gnu_flags() {
  _ARGV=("$@")
  case "${1:-}" in
    -V | --version)
      printf 'dot %s\n' "${VERSION:-unknown}"
      exit 0
      ;;
    -v)
      export DOT_VERBOSE=1
      _ARGV=("" "${@:2}")
      [[ $# -eq 1 ]] || _ARGV=("${@:2}")
      ;;
  esac
  return 0
}

# _dot_old_name WORD...: a deprecated name runs and warns until its release,
# then exits 127 like a removed one; a shortcut becomes its target. Sets
# _ARGV, and _NAME_KIND to dom when the words now start with a domain.
_dot_old_name() {
  _ARGV=("$@")
  _dot_lookup "$1"
  case "$_NAME_KIND" in
    deprecated | removed)
      if [[ "$_NAME_KIND" == removed ]] || _dot_version_ge "$VERSION" "$_NAME_UNTIL"; then
        printf "dot: 'dot %s' was removed; use 'dot %s'\n" "$1" "$_NAME_TARGET" >&2
        exit 127
      fi
      _dot_longest leg "$@" # the spelling of this exact invocation, if any
      _dot_warn_deprecated "$1" "${_BEST:-$_NAME_TARGET}" "$*"
      ;;
    shortcut)
      # shellcheck disable=SC2206 # the target is words
      _ARGV=($_NAME_TARGET "${@:2}")
      _NAME_KIND=dom _NAME_WAS="$1"
      ;;
  esac
  return 0
}

# _dot_planned DOMAIN WORD...: true when the words name a declared command
# with no route yet.
_dot_planned() {
  [[ "$_NAME_KIND" == dom && -n "${2:-}" ]] || return 1
  _dot_record cmd "$1 $2 ${3:-}" || _dot_record cmd "$1 $2"
}

# _dot_help_asked DOMAIN WORD...: `dot <spelling> --help` (or -h, before any
# `--`) shows that spelling's help and exits.
_dot_help_asked() {
  local w asked=0
  local -a spelled=()
  [[ "$_NAME_KIND" == dom ]] || return 0
  for w in "$@"; do
    case "$w" in
      --) break ;;
      --help | -h) asked=1 ;;
      -*) ;;
      *) spelled+=("$w") ;;
    esac
  done
  ((asked)) || return 0
  [[ -z "$_NAME_WAS" ]] || printf 'dot %s is short for dot %s\n\n' "$_NAME_WAS" "$_NAME_TARGET"
  _dot_help_verb_known "${spelled[@]}"
  _dot_help_spelling "${spelled[@]}" && exit 0
  return 0
}

# _dot_help_verb_known WORD...: `dot <domain> [object] <word> --help`
# resolves the word before showing help (D8): a plain word after the
# longest domain or object the words start with, when no command spells it
# (nor an old route record), is not a command and exits 127 instead of
# showing the domain's help with status 0. Words after a command are its
# arguments, and a word a fallback entry runs (_dot_entry_takes) is its
# legacy subcommand, whose help is the domain's.
_dot_help_verb_known() {
  local n key="" next
  for ((n = $#; n >= 1; n--)); do
    key="${*:1:n}"
    ! _dot_record cmd "$key" || return 0
    ! _dot_record obj "$key" || break
    ! _dot_record dom "$key" || break
  done
  ((n >= 1 && n < $#)) || return 0
  next="$((n + 1))"
  next="${!next}"
  [[ "$next" =~ ^[a-z][a-z0-9-]*$ ]] || return 0
  [[ "$_DOT_TABLE" != *$'\n'"leg|$key $next"[\ \|]* ]] || return 0
  ! _dot_entry_takes "$key" "$next" || return 0
  dot_not_a_command "$key" "$key $next"
}

# _dot_entry_takes SPELLING WORD: the fallback entry SPELLING (a domain or an
# object) hands WORD, which the table does not spell, runs it: any word,
# unless the domain's manifest lists the words its entry runs (an ent
# record), when only a listed word after the domain itself does.
_dot_entry_takes() {
  local domain="${1%% *}"
  { _dot_record dom "$1" || _dot_record obj "$1"; } && [[ "${_REC#*|}" == @* ]] || return 1
  _dot_record ent "$domain" || return 0
  [[ "$1" == "$domain" && " ${_REC%%|*} " == *" $2 "* ]]
}

# _dot_names_spelling WORD: WORD starts an ADR-020 spelling (a domain or a
# shortcut); old names skip loading help.sh and keep their own help.
_dot_names_spelling() {
  _dot_record dom "$1" && return 0
  _dot_record alias "$1" && [[ "${_REC%%|*}" == shortcut ]]
}

# _dot_spelled WORD...: `dot <domain> ...` and `dot help <term>` become the
# route that runs them today. Sets _ARGV.
_dot_spelled() {
  _ARGV=("$@")
  [[ "$_NAME_KIND" == dom || ("$1" == help && $# -gt 1) ]] || return 0
  [[ "$_NAME_KIND" != dom ]] || export DOT_LOG_DOMAIN="$1" # log.v1 (lib/dot/log.sh)
  _dot_help_asked "$@"
  _dot_resolve "$@"
  if [[ -n "$_RUN" ]]; then
    # shellcheck disable=SC2206 # a route and its leading arguments
    _ARGV=($_RUN "${@:$((_RUN_USED + 1))}")
    [[ "$_NAME_KIND" != dom ]] || _dot_lock_domain "$1"
    [[ "$_NAME_KIND" != dom ]] || _dot_check_words "$@"
    return 0
  fi
  _dot_stop_unbuilt "$@"
  [[ "$1" != help ]] || _dot_help_term "${@:2}"
  _dot_entry_rest "$@"
  return 0
}

# _dot_help_term WORD...: `dot help <spelling>` shows that spelling's help
# and exits, once its verb resolves (D8); a search term returns.
_dot_help_term() {
  _dot_names_spelling "$1" || return 0
  _dot_help_verb_known "$@"
  ! _dot_help_spelling "$@" || exit 0
}

# _dot_entry_rest DOMAIN WORD...: a plugin with an entry (route @DOMAIN)
# takes the words its table does not, as a legacy route does today.
_dot_entry_rest() {
  [[ "$_NAME_KIND" == dom ]] && _dot_record dom "$1" || return 0
  local bare="${_REC#*|}"
  bare="${bare%%|*}"
  [[ "$bare" != @* ]] || _ARGV=("$bare" "${@:2}")
  return 0
}

# _dot_names WORD...: the command line bin/dot should route; no command
# at all shows the overview. Sets _ARGV.
_dot_names() {
  _NAME_KIND="" _NAME_WAS="" _DOT_LOCK_DOMAIN=""
  _dot_gnu_flags "$@"
  set -- "${_ARGV[@]}"
  if [[ -z "$1" ]]; then
    show_help
    exit 0
  fi
  [[ "$1" != @* ]] || dot_not_a_command "" "$1" # @<domain> is the resolver's own
  _dot_old_name "$@"
  set -- "${_ARGV[@]}"
  _dot_spelled "$@"
}

# dot_not_a_command TOPIC WORDS: the one message for a spelling that runs
# nothing (ADR-020 N10, D7): it names `dot WORDS` and the help to read, on
# stderr, and exits 127. An empty TOPIC points at the overview.
dot_not_a_command() {
  echo "dot: 'dot $2' is not a command; run 'dot help${1:+ $1}'" >&2
  exit 127
}

# _dot_unknown WORD...: nothing routed WORD. A domain lists its commands
# when it was given no verb; anything else exits 127 (N10).
_dot_unknown() {
  local words="${2:-}"
  if [[ "$_NAME_KIND" == dom && (-z "$words" || "$words" == -*) ]]; then
    _dot_domain_help "$1"
    exit 0
  fi
  if [[ "$_NAME_KIND" == dom ]]; then
    [[ "${3:-}" =~ ^[a-z]+$ ]] && words="$words $3"
    echo "dot: 'dot $1 $words' is not available yet; run 'dot help $1'" >&2
    exit 127
  fi
  dot_not_a_command "" "${1:-}"
}

# _dot_stop_unbuilt WORD...: exit before the domain's own route can take a
# planned verb, or a typo after an object that is not also one of that
# route's old subcommands (`dot ai pattern x` would prompt a model).
_dot_stop_unbuilt() {
  if _dot_planned "$@"; then
    _dot_unknown "$@"
  elif [[ -n "${3:-}" && "$3" != -* && "$_DOT_TABLE" != *$'\n'"leg|$1 $2"[\ \|]* ]] &&
    _dot_record obj "$1 $2" && [[ "${_REC#*|}" != @* ]]; then
    _dot_not_a_verb "$@"
  fi
  return 0
}

# _dot_not_a_verb DOMAIN OBJECT WORD...: WORD is not a verb of the object.
# The word is named only when it is plain lowercase (never a value).
_dot_not_a_verb() {
  local word=""
  [[ ! "$3" =~ ^[a-z]+$ ]] || word=" $3"
  dot_not_a_command "$1 $2" "$1 $2$word"
}

# Help from the same table (N0.4), loaded on first use: most invocations
# never print help, and parsing help.sh on each one cost the startup budget.
# Each stand-in sources help.sh, which replaces it, then calls the real one.
_DOT_HELP_SH="${BASH_SOURCE[0]%/*}/help.sh"
for _dot_fn in _dot_help_overview _dot_help_all _dot_domain_help _dot_command_help _dot_help_spelling \
  _dot_help_search; do
  eval "$_dot_fn() {
    # shellcheck source=help.sh
    source \"\$_DOT_HELP_SH\"
    $_dot_fn \"\$@\"
  }"
done
unset _dot_fn

# _dot_user_command WORD ARGS...: for a word the table does not know. The
# stand-in is replaced the same way.
_dot_user_command() {
  # shellcheck source=user-commands.sh
  source "${BASH_SOURCE[0]%/*}/user-commands.sh"
  _dot_user_command "$@"
}

# bin/dot sources this file without arguments, so "$@" here is its own
# command line.
_dot_table_help_mode "$@"
