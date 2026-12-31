#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/cli/libexec/registry.sh; inherits set -euo pipefail
#
# `dot <word>` for a command a module brings: a module that installs
# ~/.local/bin/dot-<word> adds that word to dot. `dot cli install` keeps the
# archive, the index that names its SHA-256 and the index's signature. Before
# each run all three are checked again, without the network, and the installed
# files are compared with the archive's: a file that some other program put
# or changed there does not run (ADR-016).

[[ "${_DOT_REGISTRY_RUN_LOADED:-0}" == "1" ]] && return 0
_DOT_REGISTRY_RUN_LOADED=1

## _registry_keep_proof <archive> <folder> — keep beside an installed module
## what its commands are checked against.
_registry_keep_proof() {
  local archive="$1" proof="$2/proof" url index
  url="$(_registry_url)"
  index="$(_registry_cache_file "$url")"
  { rm -rf "${proof:?}" && mkdir -p "$proof"; } || return $?
  cp "$archive" "$proof/module.tar.gz" || return $?
  cp "$index" "$proof/index.json" || return $?
  [[ ! -s "$index.minisig" ]] || cp "$index.minisig" "$proof/index.json.minisig" || return $?
  printf '%s\n' "$url" >"$proof/url"
}

## _registry_module_words <module root> — the words a module adds to dot.
_registry_module_words() {
  _registry_module_targets "$1" | cut -f2 | sed -n 's|^\.local/bin/dot-\([a-z0-9][a-z0-9_-]*\)$|\1|p'
}

## _registry_proof_archive <module folder> — succeed when the kept archive is
## the one the kept, signed index names. Diagnostics: stderr.
_registry_proof_archive() {
  local proof="$1/proof" name want
  name="$(basename "$1")"
  [[ -s "$proof/module.tar.gz" && -s "$proof/index.json" && -s "$proof/url" ]] || {
    ui_err "$name" "installed before dot kept its signature; run 'dot cli install $name --yes'" >&2
    return 1
  }
  _registry_verify_signature "$proof/index.json" "$proof/index.json.minisig" "$(cat "$proof/url")" || return $?
  want="$(jq -r --arg name "$name" '.modules[] | select(.name == $name) | .sha256' "$proof/index.json")"
  [[ -n "$want" && "$(_dot_sha256_file "$proof/module.tar.gz")" == "$want" ]] || {
    ui_err "$name" "the kept archive is not the one the signed index names" >&2
    return 1
  }
}

## _registry_proof_files <module root> — succeed when every file the module
## installed is still the archive's, but for ~/.config, which is yours to edit.
_registry_proof_files() {
  local rel target
  while IFS=$'\t' read -r rel target; do
    [[ "$target" != .config/* ]] || continue
    cmp -s "$1/$rel" "$HOME/$target" && continue
    ui_err "changed or missing" "$(_registry_clean_stream <<<"$HOME/$target")" >&2
    return 1
  done < <(_registry_module_targets "$1")
}

## _registry_proven <module folder> <word> — succeed when the module brings
## <word> and nothing about it changed since it was published.
_registry_proven() (
  _registry_proof_archive "$1" || return $?
  tmp="$(mktemp -d -t dot-registry.XXXXXX)"
  trap 'rm -rf "${tmp:?}"' EXIT
  _registry_extract "$1/proof/module.tar.gz" "$tmp" >&2 || return $?
  words="$(_registry_module_words "$_REGISTRY_MODULE_ROOT")" || return 1
  grep -qxF -e "$2" <<<"$words" || return 1
  _registry_proof_files "$_REGISTRY_MODULE_ROOT"
)

## _registry_command <word> — print the program of an installed module that
## `dot <word>` may run; 127 when none brings it, 1 when it is not what was
## published.
_registry_command() {
  local word="${1:-}" program="$HOME/.local/bin/dot-${1:-}" record rc=127
  _registry_require_jq >&2 || return $?
  for record in "$(_registry_data_dir)"/*/installed.json; do
    jq -e --arg f "$program" '.files | index($f)' "$record" >/dev/null 2>&1 || continue
    if _registry_proven "${record%/*}" "$word"; then
      printf '%s\n' "$program"
      return 0
    fi
    rc=1
  done
  [[ "$rc" == 127 ]] ||
    ui_err "dot $word" "not run: it is not what was published; 'dot cli verify' says more" >&2
  return "$rc"
}
