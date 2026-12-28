#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The dotfiles installed by mise: the release tarball (dot-<version>.tar.gz,
# a whole chezmoi source since v0.2.568) unpacked by mise's github backend.
# dot_mise_source_verified insists on its GitHub build attestation, which mise
# alone checks only where there is one. chezmoi's sourceDir points at that
# install; ~/.dotfiles stays a development checkout. The pin lives in mise's
# own global config (~/.config/mise/config.toml, which chezmoi does not
# manage), so moving it never edits the source it pins.
#
# Sourced by plugins/system/libexec/system.sh; inherits set -euo pipefail.
# Bash 3.2 compatible; defines functions only.

[[ -n "${_DOT_MISE_SOURCE_LOADED:-}" ]] && return 0
_DOT_MISE_SOURCE_LOADED=1
_DOT_MISE_SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../../lib/dot/verified-download.sh disable=SC1091
source "${DOT_SDK:-$_DOT_MISE_SOURCE_DIR/../../../../lib/dot}/verified-download.sh"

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

## dot_mise_source_verified <version> — install <version> from the file its
## build attestation vouches for, and nothing else; `mise use` then finds it
## there. Fails, with the reason, when there is no valid attestation.
dot_mise_source_verified() {
  if [[ "${DOTFILES_INSECURE:-0}" == "1" ]]; then
    printf 'WARNING: DOTFILES_INSECURE=1: v%s of the dotfiles is installed without checking its build attestation.\n' "$1" >&2
    return 0
  fi
  dot_mise_install_attested "${DOT_MISE_SOURCE_TOOL#github:}" "$1" "dot-$1.tar.gz" 'dot-*.tar.gz' && return 0
  printf 'Refused: v%s of the dotfiles has no valid GitHub build attestation, or it could not be downloaded to check. Nothing was changed. DOTFILES_INSECURE=1 updates without the check.\n' "$1" >&2
  return 1
}

## _dot_mise_source_version <version|latest> — print it without a leading v,
## asking mise which one is the latest.
_dot_mise_source_version() {
  local version="${1#v}"
  [[ "$version" != latest ]] || version="$(cd "$HOME" && mise latest "$DOT_MISE_SOURCE_SPEC")" || version=""
  [[ -z "$version" ]] || {
    printf '%s\n' "$version"
    return 0
  }
  printf 'mise could not name the newest release of the dotfiles (offline?); nothing was changed\n' >&2
  return 1
}

## dot_mise_source_install <version|latest> — pin the dotfiles at <version>
## in mise's global config, install them, and point chezmoi at the install.
## Prints the install directory. Run from $HOME, so no project mise.toml
## (a checkout's own) takes the `mise use` instead.
dot_mise_source_install() {
  local dir version
  version="$(_dot_mise_source_version "$1")" || return 1
  dot_mise_source_verified "$version" || return 1
  (cd "$HOME" && mise use -g --pin "$DOT_MISE_SOURCE_SPEC@$version") >&2 || return 1
  dir="$(cd "$HOME" && mise where "$DOT_MISE_SOURCE_TOOL")" || return 1
  [[ -f "$dir/.chezmoiroot" ]] || {
    printf 'mise installed %s without a chezmoi source (.chezmoiroot); releases before v0.2.568 carry only the CLI\n' "$dir" >&2
    return 1
  }
  dot_chezmoi_set_source "$dir" || return 1
  printf '%s\n' "$dir"
}
