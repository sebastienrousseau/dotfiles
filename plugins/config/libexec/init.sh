#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
#
# plugins/config/libexec/init.sh
#
# `dot config init <github-user>` — bootstrap a foreign dotfiles repo through
# this framework's harness. The §3 audit roadmap calls for an analogue
# to `chezmoi init <user>` that turns this tool from "one person's
# config" into a runtime for any dotfiles user.
#
# Behavior:
#   dot config init alice                # clones github.com/alice/dotfiles via chezmoi,
#                                 # applies through the dot harness
#   dot config init https://...          # explicit URL
#   dot config init alice --dry-run      # preview without writing
#   dot config init alice --no-apply     # clone only; don't run chezmoi apply
#
# Safety:
#   - Refuses to replace an existing chezmoi source dir without --force, and
#     moves it aside with it.
#   - Disclaims that the target's scripts will run with the user's
#     privileges and prints the source URL for inspection.
#   - Verifies the source URL is HTTPS (no plain git://) so MITM is harder.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/sdk.sh disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/generations.sh disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/generations.sh"

_init_resolve_url() {
  local arg="$1"
  case "$arg" in
    http://*)
      printf "dot config init: refusing plain HTTP (use HTTPS or git+ssh)\n" >&2
      return 2
      ;;
    https://* | git@*:*)
      # Trust full URLs as-is — these are the user's explicit intent.
      printf "%s\n" "$arg"
      ;;
    */*)
      # owner/repo shorthand: validate before constructing the URL so
      # a crafted argument can't smuggle shell metacharacters into
      # downstream tooling (chezmoi init, git clone).
      if [[ ! "$arg" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
        printf "dot config init: invalid owner/repo (only [A-Za-z0-9._-]+/[A-Za-z0-9._-]+ allowed): %s\n" "$arg" >&2
        return 2
      fi
      printf "https://github.com/%s.git\n" "$arg"
      ;;
    *)
      # Bare user shorthand: same character whitelist as the path
      # segment of a GitHub URL.
      if [[ ! "$arg" =~ ^[A-Za-z0-9._-]+$ ]]; then
        printf "dot config init: invalid user (only [A-Za-z0-9._-] allowed): %s\n" "$arg" >&2
        return 2
      fi
      printf "https://github.com/%s/dotfiles.git\n" "$arg"
      ;;
  esac
}

# _init_confirm <yes>: consent to run a foreign repository. --yes is explicit
# consent; otherwise the user is asked on a terminal. With no terminal (CI, a
# pipe, an agent) or no answer the run is refused, not assumed.
_init_confirm() {
  local rc=0
  ui_confirm "Continue?" n "$1" || rc=$?
  case "$rc" in
    0) return 0 ;;
    1) ui_info "Init" "aborted by user" ;;
    *) ui_err "Refusing" "nobody confirmed; pass --yes to trust this repository" ;;
  esac
  return 1
}

# _init_consent URL SOURCE FORCE YES: SOURCE is free, or FORCE is 1, and the
# user trusts URL.
_init_consent() {
  if [[ -e "$2" || -L "$2" ]] && [[ "$3" -ne 1 ]]; then
    ui_err "Refusing" "$2 already exists; pass --force to overwrite"
    return 1
  fi
  ui_warn "Trust" "The target repo's scripts will run with your user privileges."
  ui_warn "Trust" "Inspect $1 before proceeding if you don't know the author."
  _init_confirm "$4"
}

# _init_apply SOURCE: save what the first apply changes, then apply. A foreign
# source has no hook that would save it (defaults/run_before_00-generation).
_init_apply() {
  local name
  _DOT_GEN_CHEZMOI=(chezmoi --source "$1")
  dot_gen_lock || return $?
  name="$(dot_gen_record_apply pre_init)" || {
    ui_err "Init" "cloned to $1, but nothing was applied"
    return 1
  }
  dot_gen_prune >/dev/null
  DOT_GENERATION="${name:-none}" chezmoi apply --source "$1" || return $?
  [[ -z "$name" ]] || ui_info "Undo" "dot doctor rollback puts the files it replaced back"
}

# _init_aside SOURCE: move what is there, if anything, to a name of its own and
# print that. chezmoi clones into no repository that exists: it would apply the
# old one.
_init_aside() {
  local aside name n=0
  [[ -L "$1" || (-e "$1" && (! -d "$1" || -n "$(ls -A "$1")")) ]] || return 0
  name="$1.bak.$(date +%Y%m%d-%H%M%S)"
  aside="$name"
  while [[ -e "$aside" || -L "$aside" ]]; do
    n=$((n + 1))
    aside="${name}_$n"
  done
  mv "$1" "$aside" && printf '%s\n' "$aside"
}

# _init_run URL SOURCE APPLY: clone URL into SOURCE and, when APPLY is 1, apply.
_init_run() {
  local rc=0 aside
  aside="$(_init_aside "$2")" || {
    ui_err "Init" "could not move $2 aside; nothing changed"
    return 1
  }
  [[ -z "$aside" ]] || ui_info "Kept" "what was in $2 is now in $aside"
  ui_info "chezmoi" "init --source $2 $1"
  chezmoi init --source "$2" "$1" || rc=$?
  if [[ "$rc" -eq 0 && "$3" -eq 1 ]]; then _init_apply "$2" || rc=$?; fi
  if [[ "$rc" -ne 0 ]]; then
    ui_err "Init" "chezmoi exited $rc"
    return "$rc"
  fi
  ui_ok "Init" "complete"
  if [[ "$3" -eq 1 ]]; then
    ui_info "Hint" "run 'dot doctor' to validate the new environment"
  else
    ui_info "Hint" "run 'chezmoi diff --source \"$2\"' then 'chezmoi apply --source \"$2\"' when ready"
  fi
  _init_other_source "$2"
}

# _init_other_source DIR: say so when chezmoi goes on applying from elsewhere:
# the next `dot config apply` would then put the old files back.
_init_other_source() {
  local now
  now="$(chezmoi source-path 2>/dev/null)" && [[ -n "$now" && "$now/" != "$1/"* ]] || return 0
  ui_warn "Source" "chezmoi still applies from $now. To keep using the new one, run 'chezmoi edit-config' and set sourceDir = \"$1\""
}

INIT_USAGE="dot config init <github-user|owner/repo|url> [--dry-run] [--no-apply] [--force] [--yes]"

_init_usage() {
  cat <<EOF
Usage: $INIT_USAGE

Bootstrap a foreign dotfiles repo through chezmoi + the dot harness.

Examples:
  dot config init alice                # github.com/alice/dotfiles
  dot config init alice/configs        # github.com/alice/configs
  dot config init https://example.com/repo.git
  dot config init alice --dry-run      # preview only
  dot config init alice --no-apply     # clone but don't apply

Flags:
  --dry-run, -n   Show resolved URL + target dir without cloning.
  --no-apply      Clone the source but skip 'chezmoi apply'.
  --force,   -f   Replace an existing chezmoi source dir; the old one is
                  kept beside it, as <dir>.bak.<date>.
  --yes,     -y   Trust the repository without the prompt. Required with
                  no terminal (CI, pipes, agents).

Before the apply, the files it changes are saved: 'dot doctor rollback'
puts them back. What the repository's own scripts do is not undone.
EOF
}

# _init_name WORD...: the repository, which is one word.
_init_name() {
  local word
  for word in "$@"; do
    if [[ -n "$user_arg" ]]; then
      ui_err "Too many arguments" "$word"
      return 1
    fi
    user_arg="$word"
  done
}

# _init_parse <args>: read the arguments into cmd_init's locals (bash's
# dynamic scope): user_arg, dry_run, apply, force, yes, and help once the
# usage was printed. After `--` no word is an option.
_init_parse() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run | -n) dry_run=1 ;;
      --yes | -y) yes=1 ;;
      --no-apply) apply=0 ;;
      --force | -f) force=1 ;;
      --help | -h)
        _init_usage
        help=1
        return 0
        ;;
      --)
        shift
        _init_name "$@"
        return
        ;;
      -*)
        dot_usage_error "unknown flag '$1'" "$INIT_USAGE"
        ;;
      *) _init_name "$1" || return 1 ;;
    esac
    shift
  done
}

# _init_print_plan <user|repo|url> <url> <source dir> <apply>
_init_print_plan() {
  local apply_label="no"
  [[ "$4" -ne 1 ]] || apply_label="yes"
  ui_header "Bootstrap dotfiles from $1"
  ui_info "Source URL" "$2"
  ui_info "Target dir" "$3"
  ui_info "Apply after?" "$apply_label"
}

cmd_init() {
  local user_arg="" dry_run=0 apply=1 force=0 yes=0 help=0 url source_dir
  _init_parse "$@" || return $?
  [[ "$help" -eq 0 ]] || return 0

  [[ -n "$user_arg" ]] || dot_usage_error "missing <github-user|owner/repo|url>" "$INIT_USAGE"
  url="$(_init_resolve_url "$user_arg")" || return $?

  if ! command -v chezmoi >/dev/null 2>&1; then
    ui_err "chezmoi" "not installed — run install.sh first"
    return 127
  fi
  # Chezmoi's own default, and not the source it has now: that is defaults/ in
  # the dotfiles that are applied here, which another repository has no place in.
  source_dir="${CHEZMOI_SOURCE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/chezmoi}"

  _init_print_plan "$user_arg" "$url" "$source_dir" "$apply"
  if [[ "$dry_run" -eq 1 ]]; then
    ui_ok "Dry-run" "no changes made"
    return 0
  fi

  _init_consent "$url" "$source_dir" "$force" "$yes" || return 1
  _init_run "$url" "$source_dir" "$apply"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ "${1:-}" == "init" ]]; then
    shift
  fi
  cmd_init "$@"
fi
