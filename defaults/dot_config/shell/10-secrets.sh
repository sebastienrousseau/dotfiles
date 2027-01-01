#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by dot_zshrc.tmpl / dot_bashrc; inherits set -euo pipefail from the caller.

# 10-secrets.sh: Optional secret bucket auto-loader
# Loads configured secret buckets into the current shell via
# DOTFILES_SECRETS_... are the names up to 0.2.583, read until 0.2.585.
# `dot secret export` (`dot env load` was the old spelling of this loader).

if [[ "${DOT_SECRET_AUTO_LOAD:-${DOTFILES_SECRETS_AUTO_LOAD:-0}}" != "1" ]]; then
  return 0 2>/dev/null || exit 0
fi

if ! command -v dot >/dev/null 2>&1; then
  return 0 2>/dev/null || exit 0
fi

# Walk the comma-separated bucket list with parameter expansion: no
# process substitution, no here-string, so nothing touches TMPDIR (zsh
# writes here-strings to a temp file) and it reads the same in bash and zsh.
_dot_secret_rest="${DOT_SECRET_BUCKET_NAMES:-${DOTFILES_SECRETS_BUCKET_NAMES:-}},"
while [[ -n "$_dot_secret_rest" ]]; do
  _bucket="${_dot_secret_rest%%,*}"
  _dot_secret_rest="${_dot_secret_rest#*,}"
  [[ -n "$_bucket" ]] || continue
  _dot_secret_out="$(dot secret export "$_bucket" 2>/dev/null || true)"
  case "$_dot_secret_out" in
    export\ * | typeset\ * | unset\ *)
      # `dot secret export` only emits `export KEY=VALUE` lines: keys are
      # validated shell identifiers and values are in single quotes.
      eval "$_dot_secret_out"
      ;;
    *)
      # Ignore empty or non-shell output
      ;;
  esac
done

unset _dot_secret_rest _dot_secret_out _bucket
