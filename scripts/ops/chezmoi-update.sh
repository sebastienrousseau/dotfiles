#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail

# shellcheck source=../../lib/dot/source-verify.sh
source "${BASH_SOURCE[0]%/*}/../../lib/dot/source-verify.sh"
# shellcheck source=../../lib/dot/mise-source.sh
source "${BASH_SOURCE[0]%/*}/../../lib/dot/mise-source.sh"

_build_update_args() {
  local _a _has_force=0
  if [[ -n "${DOTFILES_CHEZMOI_UPDATE_FLAGS:-}" ]]; then
    read -ra flag_array <<<"$DOTFILES_CHEZMOI_UPDATE_FLAGS"
    args+=("${flag_array[@]}")
  fi
  if [[ "${DOTFILES_CHEZMOI_VERBOSE:-0}" = "1" ]]; then
    args+=("--verbose")
  fi
  # Apply unattended by default (see chezmoi-apply.sh).
  if [[ "${DOTFILES_INTERACTIVE_APPLY:-0}" != "1" ]]; then
    # bash 3.2 takes an empty array for an unset variable.
    for _a in ${args[@]+"${args[@]}"}; do
      [[ "$_a" != "--force" ]] || _has_force=1
    done
    if [[ "$_has_force" == "0" ]]; then
      args+=("--force")
    fi
  fi
}

args=()
_build_update_args

ASYNC=false
if [[ "${DOTFILES_ASYNC_UPDATE:-0}" = "1" ]]; then
  ASYNC=true
fi
for arg in "$@"; do
  case "$arg" in
    --async) ASYNC=true ;;
    --dry-run | -n) args+=("--dry-run") ;;
    *)
      echo "dot: unknown option '$arg' for 'dot config update'" >&2
      exit 64
      ;;
  esac
done

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot/config/update"
LOG_FILE="$STATE_DIR/last.log"
STATUS_FILE="$STATE_DIR/last.status"

# apply_args: args without the flags only `chezmoi update` has; succeeds unless
# they ask for no apply.
apply_args() {
  local a wanted=0 kept=()
  for a in ${args[@]+"${args[@]}"}; do
    case "$a" in
      -a=false | --apply=false) wanted=1 ;;
      -a | -a=* | --apply | --apply=* | --recurse-submodules | --recurse-submodules=*) ;;
      *) kept+=("$a") ;;
    esac
  done
  args=(${kept[@]+"${kept[@]}"})
  return "$wanted"
}

is_dry_run() {
  case " ${args[*]+"${args[*]}"} " in
    *" --dry-run "* | *" -n "*) return 0 ;;
    *) return 1 ;;
  esac
}

# update_mise_source: the newest release, installed and applied. A dry run names
# it, and shows what the installed one would change.
update_mise_source() {
  local wanted=0 newest
  apply_args || wanted=1
  if is_dry_run; then
    newest="$(_dot_mise_source_version latest)" || return 1
    printf 'Newest release: %s (a dry run does not install it)\n' "$newest"
    ((wanted == 1)) || chezmoi apply "${args[@]}"
  elif ((wanted == 1)); then
    dot_mise_source_install latest
  else
    dot_mise_source_update ${args[@]+"${args[@]}"}
  fi
}

# finish: run the update, and record how it ended, whatever that was: dot
# doctor reads it. A dry run is no update.
finish() {
  local rc=0
  run_update || rc=$?
  is_dry_run || echo "$rc" >"$STATUS_FILE"
  return "$rc"
}

run_update() {
  local source_dir
  echo "Updating dotfiles..."
  # A checkout is updated here, not by chezmoi, which checks no signature. A
  # mise install is no checkout, so chezmoi has nothing to pull there.
  source_dir="$(chezmoi source-path 2>/dev/null)" || source_dir=""
  if dot_source_is_mise "$source_dir"; then
    update_mise_source
    return
  fi
  if dot_source_is_checkout "$source_dir"; then
    # A dry run changes nothing, the checkout included.
    is_dry_run || dot_source_update "$source_dir" || return $?
    apply_args || return 0
    dot_chezmoi_apply ${args[@]+"${args[@]}"}
    return
  fi
  # `${args[@]+...}`: with DOTFILES_INTERACTIVE_APPLY=1 no flags are added,
  # and bash 3.2 (the system bash on macOS) treats an unguarded empty array
  # expansion under `set -u` as an unbound variable — `dot update` then died
  # instead of running chezmoi.
  chezmoi update ${args[@]+"${args[@]}"}
}

# From home: in a folder with a mise.toml that nobody trusted, the chezmoi that
# mise installed only says so, and starts nothing.
cd "$HOME"

# A dry run that is seen keeps no log and no status.
{ is_dry_run && ! $ASYNC; } || mkdir -p "$STATE_DIR"

if $ASYNC; then
  echo "Updating in the background. dot doctor says so if it fails; the log: $LOG_FILE"
  finish >"$LOG_FILE" 2>&1 &
  disown || true
  exit 0
fi

is_dry_run || rm -f "$LOG_FILE" # of an earlier one, in the background: this one is seen
finish
