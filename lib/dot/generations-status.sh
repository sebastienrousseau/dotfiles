#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by lib/dot/generations.sh, whose helpers it uses; inherits
# set -euo pipefail. Bash 3.2 compatible; defines functions only.
#
# What an apply is about to change, from `chezmoi status`, so that a
# generation holds all of it (proofs/Dotfiles/Capture.lean). The paths are
# asked for relative to the home folder: status.pathStyle in a user's own
# chezmoi configuration would otherwise give others.

# _dot_gen_dir_goes REL: REL is a directory now and will not be one after
# the apply, so all it holds goes with it.
_dot_gen_dir_goes() {
  [[ -d "$HOME/$1" && ! -L "$HOME/$1" ]] || return 1
  ! "${_DOT_GEN_CHEZMOI[@]}" managed --include=dirs 2>/dev/null | grep -Fx -- "$1" >/dev/null
}

# _dot_gen_from_status: `chezmoi status` on stdin, as dot_gen_record's input.
# The second column is what an apply does: A creates, D deletes, M modifies, R
# runs a script. A line that is not understood is half of a name with a line
# break, or a status of another kind: then nobody knows what the apply changes,
# so it returns 1.
_dot_gen_from_status() {
  local line rel kind
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    rel="${line:3}"
    case "$line" in
      [\ ADM][\ R]\ [!/]*) continue ;;
      [\ ADM]A\ [!/]*) kind=one ;;
      [\ ADM][DM]\ [!/]*)
        kind=tree
        [[ "${line:1:1}" == D ]] || _dot_gen_dir_goes "$rel" || kind=one
        ;;
      *)
        _dot_gen_err "the status has a line that is not understood: $line"
        return 1
        ;;
    esac
    printf '%s\t%s\n' "$kind" "$rel"
  done
}

# _dot_gen_status ARG...: `chezmoi status ARG...`. A failure is chezmoi's own
# message and 1, or 2 when a download was the reason and is explained, unless
# the apply goes on after errors too (--keep-going): what the status cannot
# work out, that apply cannot change.
_dot_gen_status() {
  local out
  if ! out="$("${_DOT_GEN_CHEZMOI[@]}" status --exclude=scripts --path-style=relative "$@" 2>/dev/null)"; then
    if [[ " $* " != *" --keep-going "* && " $* " != *" -k "* ]]; then
      out="$("${_DOT_GEN_CHEZMOI[@]}" status --exclude=scripts --path-style=relative "$@" 2>&1 >/dev/null)" || true
      printf '%s\n' "$out" >&2
      ! dot_external_failed "$out" || return 2
      return 1
    fi
  fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

# dot_gen_record_apply REASON ARG...: save what `chezmoi apply ARG...` would
# change. Prints the generation's name, or nothing when there is nothing to
# change. Returns 1, and the apply must not run, when it cannot be saved or
# an interrupted rollback has not been finished; 2 when a download failed.
dot_gen_record_apply() {
  local reason="$1" status lines rc=0
  shift
  if [[ -n "$(dot_gen_pending)" ]]; then
    _dot_gen_err "a rollback to $(dot_gen_pending) was interrupted; finish it first: dot doctor rollback"
    return 1
  fi
  status="$(_dot_gen_status "$@")" || rc=$?
  if ((rc != 0)); then
    ((rc == 2)) || _dot_gen_err "chezmoi cannot tell what the apply changes, so nothing was saved"
    return "$rc"
  fi
  lines="$(_dot_gen_from_status <<<"$status")" || {
    _dot_gen_err "so what the apply changes is not known, and nothing was saved"
    return 1
  }
  [[ -n "$lines" ]] || return 0
  dot_gen_record "$reason" <<<"$lines"
}
