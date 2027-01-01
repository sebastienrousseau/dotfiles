#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/cli/libexec/registry.sh; inherits set -euo pipefail
#
# Which registry is asked: DOTFILES_REGISTRY_URL, the `url` in
# ~/.config/dotfiles/registry.toml, or the default. That file is the user's:
# `dot cli registry set` changes its one line (proofs/Dotfiles/Modules.lean).

[[ "${_DOT_REGISTRY_URL_LOADED:-0}" == "1" ]] && return 0
_DOT_REGISTRY_URL_LOADED=1

_registry_default_url() {
  printf '%s\n' "https://doc.dotfiles.io/registry.json"
}

## _registry_get <url> <output> [max-time] — fetch it, or, when the default
## registry does not answer, the same file of the repository it is made from.
## Who sends it is not trusted either way: the signature and the SHA-256 are.
_registry_get() {
  local own="https://doc.dotfiles.io/registry"
  _registry_curl "$@" && return 0
  [[ "$1" == "$own"[./]* ]] || return 1
  _registry_curl "https://raw.githubusercontent.com/sebastienrousseau/dotfiles/main/docs/registry${1#"$own"}" "${@:2}"
}

_registry_config_file() {
  printf '%s/dotfiles/registry.toml\n' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

## _registry_url_in <file> — the value of its first `url`: what is between the
## quotes, or the word up to a blank.
_registry_url_in() {
  awk '/^url[ \t]*=/ {
    sub(/^url[ \t]*=[ \t]*/, "")
    q = substr($0, 1, 1)
    if (q == "\"" || q == "\047") { $0 = substr($0, 2); if (i = index($0, q)) $0 = substr($0, 1, i - 1) }
    else sub(/[ \t].*/, "")
    print
    exit
  }' "$1"
}

_registry_url() {
  local cfg u=""
  if [[ -n "${DOTFILES_REGISTRY_URL:-}" ]]; then
    printf '%s\n' "$DOTFILES_REGISTRY_URL"
    return
  fi
  cfg="$(_registry_config_file)"
  [[ ! -f "$cfg" ]] || u="$(_registry_url_in "$cfg")"
  printf '%s\n' "${u:-$(_registry_default_url)}"
}

## _registry_url_ok <url> — https:// or file://, and nothing that would end
## the line or the quotes it is written in.
_registry_url_ok() {
  [[ "$1" =~ ^(https://|file://) && "$1" != *[[:space:][:cntrl:]\"\\]* ]]
}

## _registry_url_put <url> <file> — the text of <file>, if it is there, with
## <url> in its first `url` line, or in a new one on top.
_registry_url_put() {
  local line="url = \"$1\""
  if [[ -f "$2" ]] && grep -q '^url[[:blank:]]*=' "$2"; then
    LINE="$line" awk '!put && /^url[ \t]*=/ { print ENVIRON["LINE"]; put = 1; next } { print }' "$2"
  else
    printf '%s\n' "$line"
    [[ ! -f "$2" ]] || cat "$2"
  fi
}

## _registry_url_file — the file to write: the one the config file links to,
## so that a link stays one.
_registry_url_file() {
  local file link n=0
  file="$(_registry_config_file)"
  while [[ -L "$file" && "$n" -lt 40 ]]; do
    link="$(readlink "$file")"
    [[ "$link" == /* ]] || link="$(dirname "$file")/$link"
    file="$link"
    n=$((n + 1))
  done
  printf '%s\n' "$file"
}

## _registry_url_write <url> <file> — through a file beside it, so that nobody
## reads half of one. The file keeps its mode.
_registry_url_write() {
  local tmp
  mkdir -p "$(dirname "$2")" && tmp="$(mktemp "$2.XXXXXX")" || return 1
  { [[ ! -f "$2" ]] || cp -p "$2" "$tmp"; } && _registry_url_put "$1" "$2" >"$tmp" && mv "$tmp" "$2" && return 0
  rm -f "$tmp"
  return 1
}

## _registry_set_url <url> — persist the registry URL to the user config.
_registry_set_url() {
  local new_url="${1:-}" cfg
  [[ -n "$new_url" ]] || dot_usage_error "missing URL" "dot cli registry set <url>"
  # The index is also minisign-verified on every fetch; HTTPS keeps it
  # confidential and fresh. file:// is for local testing only (the bench
  # script and unit tests use it, with DOTFILES_REGISTRY_UNSIGNED=1).
  if ! _registry_url_ok "$new_url"; then
    ui_err "set-url" "registry URL must use https:// (or file:// for local testing), without blanks, quotes or backslashes; got: $(_registry_clean_stream <<<"$new_url")"
    return 1
  fi
  cfg="$(_registry_url_file)"
  _registry_url_write "$new_url" "$cfg" || {
    ui_err "set-url" "failed to write $cfg"
    return 1
  }
  ui_ok "registry" "set to $new_url ($cfg)"
}
