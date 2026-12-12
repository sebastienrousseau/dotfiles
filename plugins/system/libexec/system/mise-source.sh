#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The dotfiles installed by mise: the release tarball (dot-<version>.tar.gz,
# a whole chezmoi source since v0.2.568) unpacked by mise's github backend,
# which checks its GitHub attestation. chezmoi's sourceDir points at that
# install; ~/.dotfiles stays a development checkout. The pin lives in mise's
# own global config (~/.config/mise/config.toml, which chezmoi does not
# manage), so moving it never edits the source it pins.
#
# Sourced by plugins/system/libexec/system.sh; inherits set -euo pipefail.
# Bash 3.2 compatible; defines functions only.

[[ -n "${_DOT_MISE_SOURCE_LOADED:-}" ]] && return 0
_DOT_MISE_SOURCE_LOADED=1

DOT_MISE_SOURCE_TOOL="github:sebastienrousseau/dotfiles"
# First-party, so no release-age gate (as conf.d does for the other
# github:sebastienrousseau/* tools); the asset is the dot tarball, not the
# zip or the installer script the release also carries.
DOT_MISE_SOURCE_SPEC="${DOT_MISE_SOURCE_TOOL}[asset_pattern=dot-*.tar.gz,minimum_release_age=0s]"

## dot_source_is_mise <path> — succeed when <path> (chezmoi's source path or
## sourceDir) lies in mise's install of the dotfiles.
dot_source_is_mise() {
  case "$1" in
    */installs/github-sebastienrousseau-dotfiles/*) return 0 ;;
    *) return 1 ;;
  esac
}

## dot_chezmoi_config_file — the chezmoi config file this host uses.
dot_chezmoi_config_file() {
  printf '%s\n' "${DOT_CHEZMOI_CONFIG_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml}"
}

## dot_chezmoi_set_source <dir> — set the top-level sourceDir in the chezmoi
## config, keeping every other key; written atomically. Mirrors
## install.sh's ensure_chezmoi_source, which cannot source this file.
dot_chezmoi_set_source() {
  local file line tmp
  file="$(dot_chezmoi_config_file)"
  line="sourceDir = \"$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')\""
  mkdir -p "$(dirname "$file")" || return 1
  if [[ ! -f "$file" ]]; then
    printf '%s\n' "$line" >"$file"
    return
  fi
  tmp="$(mktemp "$file.XXXXXX")" || return 1
  # shellcheck disable=SC2016
  if DOT_LINE="$line" awk '
    !done && /^[[:space:]]*\[/ { print ENVIRON["DOT_LINE"]; done = 1 }
    !done && /^[[:space:]]*sourceDir[[:space:]]*=/ { print ENVIRON["DOT_LINE"]; done = 1; next }
    { print }
    END { if (!done) print ENVIRON["DOT_LINE"] }' "$file" >"$tmp"; then
    mv "$tmp" "$file"
  else
    rm -f "$tmp"
    return 1
  fi
}

## dot_mise_source_install <version|latest> — pin the dotfiles at <version>
## in mise's global config, install them, and point chezmoi at the install.
## Prints the install directory. Run from $HOME, so no project mise.toml
## (a checkout's own) takes the `mise use` instead.
dot_mise_source_install() {
  local dir
  (cd "$HOME" && mise use -g --pin "$DOT_MISE_SOURCE_SPEC@${1#v}") >&2 || return 1
  dir="$(cd "$HOME" && mise where "$DOT_MISE_SOURCE_TOOL")" || return 1
  [[ -f "$dir/.chezmoiroot" ]] || {
    printf 'mise installed %s without a chezmoi source (.chezmoiroot); releases before v0.2.568 carry only the CLI\n' "$dir" >&2
    return 1
  }
  dot_chezmoi_set_source "$dir" || return 1
  printf '%s\n' "$dir"
}
