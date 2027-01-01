#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/names.sh; inherits set -euo pipefail
#
# A word that dot's own table does not know. Loaded only then, so that it
# costs the other commands nothing.

# _dot_module_command WORD ARGS...: the command an installed module brings,
# once its signature and files are checked
# (plugins/cli/libexec/registry/registry-run.sh). Returns when none does.
_dot_module_command() {
  local record program rc=0
  [[ -x "$HOME/.local/bin/dot-$1" ]] || return 0
  for record in "${XDG_DATA_HOME:-$HOME/.local/share}"/dotfiles/modules/*/installed.json; do
    [[ -f "$record" ]] || return 0
    program="$(bash "${BASH_SOURCE[0]%/*}/../../plugins/cli/libexec/registry.sh" command "$1")" || rc=$?
    [[ "$rc" != 0 ]] || exec "$program" "${@:2}"
    [[ "$rc" == 127 ]] || exit "$rc"
    return 0
  done
}

# _dot_part_off_stop WORD: stop when it is a part that is switched off.
_dot_part_off_stop() {
  [[ "${_DOT_PARTS_OFF:-}" == *" $1 "* ]] || return 0
  echo "dot: 'dot $1' is switched off; 'dot cli install $1 --yes' brings it back [dot.cli.E0001]" >&2
  exit 127
}

# _dot_part_missing_stop WORD: stop when it is a part of dot that this one does
# not have. The groups name every part, whatever is installed.
_dot_part_missing_stop() {
  local kind parts
  [[ "$_NAME_KIND" != dom ]] || return 0
  while IFS='|' read -r kind _ _ parts _; do
    [[ "$kind" == grp && " $parts " == *" $1 "* ]] || continue
    echo "dot: 'dot $1' is a part of dot that is not installed here; 'dot cli install $1 --yes' installs it [dot.cli.E0001]" >&2
    exit 127
  done <"${BASH_SOURCE[0]%/*}/data/groups.txt"
}

# _dot_user_command WORD ARGS...: a module's command or, from before
# plugins, ~/.config/dotfiles/commands/WORD.sh, then
# dot-WORD beside bin/dot or on PATH. Those are user-writable, and ADR-016
# rules out discovering what to run that way, so one runs only with
# DOT_ALLOW_PATH_PLUGINS=1, with a deprecation warning. Without it, the file
# found is named and the word is unknown. Returns when nothing runs, as for a
# domain (`dot ui`, dot-ui).
_dot_user_command() {
  local word="$1" user cmd self
  _dot_part_off_stop "$word"
  [[ "$_NAME_KIND" != dom && "$word" =~ ^[a-z0-9][a-z0-9_-]*$ ]] || return 0
  _dot_module_command "$@"
  _dot_part_missing_stop "$word"
  shift
  user="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/commands/$word.sh"
  self="$(cd "$(dirname "$(readlink -f "$0" 2>/dev/null || echo "$0")")" && pwd)"
  if [[ -f "$user" ]]; then
    cmd="$user"
  elif [[ -x "$self/dot-$word" ]]; then
    cmd="$self/dot-$word"
  else
    cmd="$(command -v "dot-$word" 2>/dev/null)" || return 0
  fi
  if [[ "${DOT_ALLOW_PATH_PLUGINS:-0}" != 1 ]]; then
    echo "dot: not running $cmd: user commands are off (DOT_ALLOW_PATH_PLUGINS=1 runs them, deprecated)" >&2
    return 0
  fi
  echo "dot: running $cmd (DOT_ALLOW_PATH_PLUGINS=1; deprecated, 'dot cli install' replaces it)" >&2
  # A user command runs in a subshell, so its `exit` does not end dot early.
  if [[ "$cmd" == "$user" ]]; then
    # shellcheck disable=SC1090
    (source "$cmd" "$@")
    exit $?
  fi
  exec "$cmd" "$@"
}
