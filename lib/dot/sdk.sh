#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by the plugins (through $DOT_SDK) and by lib/dot/utils.sh.
# The plugin SDK, v1 (P2.2): everything a bundled plugin may load from the
# host. A plugin sources "$DOT_SDK/sdk.sh" (bin/dot exports DOT_SDK, this
# directory) and, when it needs them, the other SDK files beside it:
# ui.sh, log.sh, platform.sh, preflight.sh, probe.sh, verified-download.sh,
# ai-roster.sh, lock.sh, agent-runtime.sh (the ai and session plugins
# share it), agent-sandbox.sh (the ai and agent plugins share it),
# fleet-hosts.sh (the fleet and ai plugins share it), generations.sh (the
# config and doctor plugins share it), source-tree.sh (which tree is applied),
# whole-file.sh (a file written whole or not at all),
# policy-program.sh (where dot-policy is; the agent, ai, cli and fleet plugins
# share it),
# launchd.sh (the ai and system plugins share it), install-go-helper.sh (the
# mcp plugin shares it with the apply), parts.sh (what a check's parts add
# up to; the ai and config plugins share it), provision-state.sh (the installer
# and the doctor share it), and source-verify.sh and mise-source.sh
# (dot system update shares them with scripts/ops/chezmoi-update.sh).
# tools/ci/check-plugin-imports.py fails a plugin that sources
# anything else outside its own directory.
#
# This file loads ui.sh, platform.sh and preflight.sh, and defines the
# helpers plugins call: the source tree, scripts, commands, messages and
# the command banner. lib/dot/utils.sh builds the host's helpers on it.
# Bash 3.2 compatible; inherits set -euo pipefail.

# Re-source guard: cheap short-circuit when sourced from multiple modules.
[[ "${_DOT_SDK_LOADED:-0}" == "1" ]] && return 0
_DOT_SDK_LOADED=1

# _dot_is_plain_path PATH: whether PATH is absolute and has no `.`, `..` or
# empty part, so that cd and pwd would only say it again, in a process.
_dot_is_plain_path() {
  [[ "$1" == /* && "$1/" != *//* && "$1/" != */./* && "$1/" != */../* ]]
}

_DOT_SDK_DIR="${BASH_SOURCE[0]%/*}"
_dot_is_plain_path "$_DOT_SDK_DIR" || _DOT_SDK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The SDK that loaded is the one a plugin started from here gets.
export DOT_SDK="$_DOT_SDK_DIR"
# shellcheck source=ui.sh
source "$_DOT_SDK_DIR/ui.sh"
# shellcheck source=platform.sh
source "$_DOT_SDK_DIR/platform.sh"
# shellcheck source=preflight.sh
source "$_DOT_SDK_DIR/preflight.sh"

_DOT_SOURCE_DIR_CACHE=""

# The three helpers below set resolve_source_dir's `dir` (bash's dynamic
# scope): a $( ) for each would add a process to every command.

# _dot_sdk_checkout: dir becomes the checkout this file is in, two levels up,
# when it is in one.
_dot_sdk_checkout() {
  if [[ "$_DOT_SDK_DIR" == /*/lib/dot && -f "$_DOT_SDK_DIR/ui.sh" ]]; then
    dir="${_DOT_SDK_DIR%/lib/dot}"
  fi
}

# _dot_sdk_installed: dir becomes the source folder of an installed host.
_dot_sdk_installed() {
  if [ -n "${CHEZMOI_SOURCE_DIR:-}" ] && [ -d "$CHEZMOI_SOURCE_DIR" ]; then
    dir="$CHEZMOI_SOURCE_DIR"
  elif [ -d "$HOME/.dotfiles" ]; then
    dir="$HOME/.dotfiles"
  elif [ -d "$HOME/.local/share/chezmoi" ]; then
    dir="$HOME/.local/share/chezmoi"
  fi
}

# _dot_has_link PATH: whether PATH, or a folder above it, is a symlink.
_dot_has_link() {
  local path="$1"
  while [[ -n "$path" ]]; do
    [[ ! -L "$path" ]] || return 0
    path="${path%/*}"
  done
  return 1
}

# _dot_sdk_real_path: resolve dir's symlinks for consistent path handling.
_dot_sdk_real_path() {
  ! _dot_is_plain_path "$dir" || _dot_has_link "$dir" || return 0
  if command -v realpath >/dev/null 2>&1; then
    dir="$(realpath "$dir")"
  elif command -v readlink >/dev/null 2>&1; then
    dir="$(readlink -f "$dir" 2>/dev/null || echo "$dir")"
  fi
}

## resolve_source_dir — Locate the dotfiles source tree.
## Checks (in order): relative to this script, $CHEZMOI_SOURCE_DIR,
## ~/.dotfiles, ~/.local/share/chezmoi. Caches the result for the process.
## Prints the absolute path (or empty string if not found). Exit: always 0.
resolve_source_dir() {
  local REPLY
  _dot_find_source
  printf "%s\n" "$REPLY"
}

# _dot_find_source: resolve_source_dir in REPLY, without a process.
_dot_find_source() {
  REPLY="${_DOT_SOURCE_DIR_CACHE:-}"
  [[ -z "$REPLY" || ! -d "$REPLY" ]] || return 0

  local dir=""
  _dot_sdk_checkout
  [[ -n "$dir" ]] || _dot_sdk_installed
  if [[ -n "$dir" ]]; then
    _dot_sdk_real_path
    _DOT_SOURCE_DIR_CACHE="$dir"
  fi
  REPLY="$dir"
}

## run_script — Resolve source dir, find a script, exec it (never returns).
## Usage: run_script <relative-script-path> <not-found-label> [args...]
## Exit: 1 if source dir or script not found; otherwise execs into the script.
run_script() {
  local script_rel="$1"
  local label="$2"
  shift 2
  local src_dir cm_src_dir REPLY
  _dot_find_source
  src_dir="$REPLY"
  if [ -z "$src_dir" ]; then
    echo "Dotfiles source not found. [dot.cli.E0008]" >&2
    exit 1
  fi
  # Post-Phase-4b (v0.2.503) chezmoi-tracked content (dot_config/,
  # dot_local/, .chezmoitemplates/, …) lives under the subdir named
  # in `.chezmoiroot` (typically `defaults/`). Try the chezmoi-source
  # path first, fall back to the repo root for scripts/ + lib/ + bin/
  # which stay at the root regardless.
  _dot_find_chezmoi_source
  cm_src_dir="$REPLY"
  if [ -n "$cm_src_dir" ] && [ -f "$cm_src_dir/$script_rel" ]; then
    exec bash "$cm_src_dir/$script_rel" "$@"
  elif [ -f "$src_dir/$script_rel" ]; then
    exec bash "$src_dir/$script_rel" "$@"
  else
    echo "$label not found." >&2
    exit 1
  fi
}

## run_own_script — Run a script of the calling part, wherever the part lives.
## A part's scripts are in its libexec/, beside or below the file that calls.
## Usage: run_own_script <file below libexec/> <label> [args...]
run_own_script() {
  local dir="${BASH_SOURCE[1]%/*}" file="$1" label="$2"
  shift 2
  [[ "$dir" == */libexec ]] || dir="$dir/libexec"
  if [[ ! -f "$dir/$file" ]]; then
    echo "$label not found." >&2
    exit 1
  fi
  exec bash "$dir/$file" "$@"
}

## dot_ask — Run another part's command, wherever that part is installed.
## Usage: dot_ask <part> [args...]; its output and exit code are the command's,
## and dot itself answers for a part that is not there.
dot_ask() {
  bash "${_DOT_SDK_DIR%/lib/dot}/bin/dot" "$@"
}

## dot_part_here — Whether a part is installed, without asking for anything.
## Usage: dot_part_here <part>
dot_part_here() {
  [[ -f "${_DOT_SDK_DIR%/lib/dot}/plugins/$1/dot-plugin.toml" ]]
}

## require_source_dir — Print source dir path or exit 1 if not found.
require_source_dir() {
  local src_dir
  src_dir="$(resolve_source_dir)"
  if [ -z "$src_dir" ]; then
    echo "Dotfiles source not found. [dot.cli.E0008]" >&2
    exit 1
  fi
  echo "$src_dir"
}

## resolve_chezmoi_source_dir — Print the path chezmoi treats as its
## source root. Post-Phase-4b (v0.2.503) this descends into the
## subdir named in .chezmoiroot (typically "defaults"). For chezmoi-
## tracked content (.chezmoidata.toml, .chezmoitemplates/, dot_config/,
## etc.). For scripts/, lib/, tools/ at the repo root, use
## resolve_source_dir instead.
resolve_chezmoi_source_dir() {
  local REPLY
  _dot_find_chezmoi_source
  [[ -z "$REPLY" ]] || printf "%s\n" "$REPLY"
}

# _dot_find_chezmoi_source: resolve_chezmoi_source_dir in REPLY, without a
# process.
_dot_find_chezmoi_source() {
  local sub=""
  _dot_find_source
  [[ -n "$REPLY" && -f "$REPLY/.chezmoiroot" ]] || return 0
  IFS= read -r sub <"$REPLY/.chezmoiroot" || true
  sub="${sub//[[:space:]]/}"
  [[ -z "$sub" || ! -d "$REPLY/$sub" ]] || REPLY="$REPLY/$sub"
}

## has_command <name> — Return 0 if <name> is on PATH, 1 otherwise.
has_command() {
  command -v "$1" >/dev/null 2>&1
}

## dot_need_tool <tool> <what needs it> — die unless <tool> is on PATH.
dot_need_tool() {
  has_command "$1" || die "$1 not installed (required for $2) [dot.cli.E0009]"
}

## validate_name <name> [label] — Die if name contains unsafe characters.
## Allowed: [a-zA-Z0-9._-], with no leading '.': `..` is a path, not a name.
## This prevents shell injection when names appear in paths or eval contexts.
## Exit: 0 if valid, calls die() if invalid.
validate_name() {
  local name="$1" label="${2:-name}"
  # In another locale the ranges take in letters such as é.
  local LC_ALL=C
  if [[ ! "$name" =~ ^[a-zA-Z0-9_-][a-zA-Z0-9._-]*$ ]]; then
    die "Invalid $label: $name (only alphanumeric, dash, underscore, dot allowed, no leading dot)"
  fi
}

## die <message> [code] — Print error to stderr and exit (default code 1).
die() {
  ui_err "$1" >&2
  exit "${2:-1}"
}

## dot_usage_error <message> [usage] — A usage error (ADR-020 N10): print
## "dot: <message>" and, when given, the usage line to stderr, then exit 64.
## For a bad flag, a missing argument or an argument out of range; a word
## that is not a command is dot_unknown_command's.
dot_usage_error() {
  _dot_usage_exit dot.cli.E0005 "$@"
}

# _dot_usage_exit ID MESSAGE [USAGE]: a usage error under its error id.
_dot_usage_exit() {
  printf 'dot: %s [%s]\n' "$2" "$1" >&2
  [[ -z "${3:-}" ]] || printf 'usage: %s\n' "$3" >&2
  exit 64
}

## dot_check_options <command> <options> [args...] — refuse, with exit 64,
## an option among the args that is not one of <options> (words in one
## string). For a command that changes or deletes something: a mistyped
## --dry-run must not run it. What follows `--` is not an option.
dot_check_options() {
  local command="$1" options="$2" arg
  shift 2
  for arg in "$@"; do
    [[ "$arg" != -- ]] || return 0
    [[ "$arg" != -* || " $options " == *" $arg "* ]] ||
      _dot_usage_exit dot.cli.E0004 "unknown option '$arg' for '$command'" "$command${options:+ [${options// /] [}]}"
  done
}

## dot_unknown_command <help-topic> <words> — WORDS name no command: print
## the one message lib/dot/names.sh gives for that and exit 127 (N10).
dot_unknown_command() {
  if ! declare -F dot_not_a_command >/dev/null; then
    # shellcheck source=names.sh
    source "$_DOT_SDK_DIR/names.sh"
  fi
  dot_not_a_command "$@"
}

## dot_build_root — the private build-cache root mise points Go, pip, uv and
## Zig at (DOT_BUILD_ROOT, else $XDG_CACHE_HOME/dot/builds).
dot_build_root() {
  printf '%s\n' "${DOT_BUILD_ROOT:-${XDG_CACHE_HOME:-$HOME/.cache}/dot/builds}"
}

## dot_build_cache_kb <dir> — DIR's size in KiB; 0 when it does not exist.
dot_build_cache_kb() {
  local kb=0
  [[ ! -d "$1" ]] || kb="$(du -sk "$1" 2>/dev/null | awk '{ print $1 }')"
  printf '%s\n' "${kb:-0}"
}

## dot_build_cache_stamp — where the last measurement of the build caches is
## kept: one line, "<epoch> <KiB> <root it measured>".
dot_build_cache_stamp() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/dot/build-cache-kb"
}

## dot_build_cache_refresh — measure the build caches now and record it.
## Walking a large cache takes seconds (25 GB: over 20 s), so only
## dot_build_cache_warn's background refresh and tests call this.
dot_build_cache_refresh() {
  local stamp kb root
  stamp="$(dot_build_cache_stamp)"
  root="$(dot_build_root)"
  kb="$(dot_build_cache_kb "$root")"
  mkdir -p "${stamp%/*}" && printf '%s %s %s\n' "$(date +%s)" "$kb" "$root" >"$stamp.$$" &&
    mv -f "$stamp.$$" "$stamp"
}

## dot_build_cache_warn — warn (ui_warn) when the build caches exceed
## DOT_BUILD_CACHE_WARN_GB (10) GiB, with the command that prunes them (P9).
## It reads the recorded measurement and never walks the cache itself: a
## missing, day-old or other-root one is refreshed in the background for
## the next run.
## Silent otherwise; always 0.
dot_build_cache_warn() {
  local limit="${DOT_BUILD_CACHE_WARN_GB:-10}" stamp at=0 kb=0 measured=""
  [[ "$limit" =~ ^[0-9]+$ ]] || limit=10
  stamp="$(dot_build_cache_stamp)"
  [[ ! -s "$stamp" ]] || read -r at kb measured <"$stamp" || :
  [[ "$at" =~ ^[0-9]+$ && "$kb" =~ ^[0-9]+$ && "$measured" == "$(dot_build_root)" ]] || at=0 kb=0
  if (($(date +%s) - at > 86400)); then
    (dot_build_cache_refresh >/dev/null 2>&1 &)
  fi
  ((kb > limit * 1024 * 1024)) || return 0
  ui_warn "Build caches" "$((kb / 1024 / 1024)) GiB in $(dot_build_root); 'dot system clean --caches' prunes them"
}

# Print warning message
warn() {
  ui_warn "$1" >&2
}

# Print info message
info() {
  ui_info "$1"
}

# Print the dot logo once per process for interactive sessions.
ui_logo_once() {
  local title="${1:-Dot}"
  ui_init
  if [[ "${DOTFILES_SHOW_LOGO:-1}" != "1" ]]; then
    return
  fi
  if [[ ! -t 1 ]]; then
    return
  fi
  if [[ "${DOTFILES_LOGO_PRINTED:-0}" = "1" ]]; then
    return
  fi
  ui_product_banner "$title"
}

# _dot_version_in <file> <pattern>: version becomes what <pattern> takes from
# its first line in <file>, when there is none yet.
_dot_version_in() {
  local line
  [[ -z "$version" && -f "$1" ]] || return 0
  while [[ -z "$version" ]] && IFS= read -r line; do
    [[ ! "$line" =~ $2 ]] || version="${BASH_REMATCH[1]}"
  done <"$1"
}

## dotfiles_version — print the version in package.json, else in the settings
## of the dotfiles (a package has no package.json), else $DOTFILES_VERSION,
## else that of the dot beside this library (an image has neither file), else
## unknown.
dotfiles_version() {
  local version="" REPLY
  _dot_find_source
  if [[ -n "$REPLY" ]]; then
    _dot_version_in "$REPLY/package.json" '^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([0-9][0-9.]*)"'
    _dot_version_in "$REPLY/defaults/.chezmoidata.toml" '^dotfiles_version[[:space:]]*=[[:space:]]*"([0-9][0-9.]*)"'
  fi
  version="${version:-${DOTFILES_VERSION:-}}"
  _dot_version_in "$_DOT_SDK_DIR/../../bin/dot" '^VERSION="([0-9][0-9.]*)"'
  printf "%s\n" "${version:-unknown}"
}

# dot_command_summary CMD: the command table's summary for CMD: the plugin's
# own `<domain> CMD` (bin/dot passes the domain as DOT_DOMAIN), else a
# domain or full command spelled CMD; a generic line when the table has
# none. The table is generated from the plugin manifests, so no command is
# described here.
dot_command_summary() {
  local summary=""
  [[ -n "${1:-}" && -f "$_DOT_SDK_DIR/data/commands.txt" ]] &&
    summary="$(awk -F'|' -v c="$1" -v d="${DOT_DOMAIN:-}" '
      $1 == "cmd" && d != "" && $2 == d " " c { own = $NF }
      ($1 == "dom" || $1 == "cmd") && $2 == c && any == "" { any = $NF }
      END { print (own != "" ? own : any) }' "$_DOT_SDK_DIR/data/commands.txt")"
  printf '%s\n' "${summary:-Run a dotfiles command.}"
}

## dot_ui_command_banner <section> [command] [args...] — print the logo and what the command does; nothing with --json. bin/dot says which command it is (DOT_COMMAND); [command] is for a script run without it.
dot_ui_command_banner() {
  local section="${1:-Dot}"
  local cmd="${DOT_COMMAND:-${2:-}}"
  shift 2 || true
  local version summary REPLY

  for arg in "$@"; do
    case "$arg" in
      --json | -j)
        return
        ;;
    esac
  done

  ui_logo_once "Dot • $section"

  if [[ "${DOTFILES_SHOW_LOGO:-1}" != "1" ]] || [[ ! -t 1 ]]; then
    return
  fi

  version="$(dotfiles_version)"
  summary="$(dot_command_summary "$cmd")"

  ui_key_value "Version" "v${version}"
  if [[ -n "$cmd" ]]; then
    ui_key_value "Command" "dot ${cmd}"
  fi
  _ui_fold "$summary" 17
  ui_key_value "Summary" "$REPLY"
  printf "\n"
}
