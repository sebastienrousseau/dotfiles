#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What defaults/.chezmoiexternal.toml.tmpl has chezmoi download. chezmoi reads
# those files before it writes any, so when one cannot be fetched it applies
# nothing, whatever its flags (--exclude=externals and --keep-going included),
# and says no more than what the network answered. DOTFILES_EXTERNALS=0 leaves
# them out of the source, so everything else can be applied.
#
# Sourced by lib/dot/generations.sh and lib/dot/mise-source.sh; inherits
# set -euo pipefail.
# Bash 3.2 compatible; defines functions only.

[[ -n "${_DOT_EXTERNALS_LOADED:-}" ]] && return 0
_DOT_EXTERNALS_LOADED=1

## dot_external_failed <chezmoi's message> — when chezmoi stopped because a file
## could not be downloaded, name that file on stderr and say how to apply the rest.
## Exit: 1 when something else stopped it, having said nothing.
dot_external_failed() {
  local found
  found="$(sed -nE 's/^chezmoi: ([^ :]+: )?(Get ")?(https?:\/\/[^ "]+)"?: .*/\3/p' <<<"$1" | head -n 1)"
  [[ -n "$found" ]] || return 1
  printf 'dot: no file was changed, because this one could not be downloaded: %s\nCheck the network and try again, or apply everything else now: DOTFILES_EXTERNALS=0 dot config apply\n' "$found" >&2
}

## dot_chezmoi_apply [chezmoi apply flags] — chezmoi apply, for the updates. When
## it fails, ask chezmoi again whether a download was the reason, and explain it:
## its own output went straight to the user.
dot_chezmoi_apply() {
  local rc=0
  chezmoi apply "$@" || rc=$?
  ((rc == 0)) || dot_external_failed "$(chezmoi status --exclude=scripts 2>&1 >/dev/null </dev/null)" || true
  return "$rc"
}
