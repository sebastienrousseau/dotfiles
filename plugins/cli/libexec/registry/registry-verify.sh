#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/cli/libexec/registry.sh; inherits set -euo pipefail
#
# `dot cli verify [name]`: is an installed module still what the signed index
# vouches for? The archive is fetched again and checked against the index's
# SHA-256, then compared with the copy dot kept and with the files in $HOME.

[[ "${_DOT_REGISTRY_VERIFY_LOADED:-0}" == "1" ]] && return 0
_DOT_REGISTRY_VERIFY_LOADED=1

## _registry_verify_expected <name> <record> — the metadata to check against:
## the signed index's, or, for a version it no longer lists, the record the
## install left, which is said since it is not signed.
_registry_verify_expected() {
  local metadata have
  metadata="$(_registry_module_metadata "$1")" || return $?
  have="$(jq -r '.version' "$2")"
  if [[ "$(jq -r '.version' <<<"$metadata")" == "$have" ]]; then
    printf '%s\n' "$metadata"
    return 0
  fi
  ui_warn "$1" "v$have is no longer in the signed index; checked against the record of its install, which is not signed" >&2
  jq -c . "$2"
}

## _registry_verify_files <name> <module root> <kept copy> — compare, naming
## every file that differs.
_registry_verify_files() {
  local name="$1" root="$2" kept="$3" rel target rc=0
  if ! diff -r "$root" "$kept" >/dev/null 2>&1; then
    ui_err "$name" "the copy dot kept is not what was published: $kept"
    rc=1
  fi
  while IFS=$'\t' read -r rel target; do
    cmp -s "$root/$rel" "$HOME/$target" && continue
    ui_err "$name" "changed or missing: ~/$(_registry_clean_stream <<<"$target")"
    rc=1
  done < <(_registry_module_targets "$root")
  return "$rc"
}

_registry_verify_module() (
  name="$1"
  record="$(_registry_data_dir)/$name/installed.json"
  [[ "$name" =~ ^[a-z0-9][a-z0-9-]{0,31}$ && -f "$record" ]] || {
    ui_err "verify" "not installed: $name"
    return 1
  }
  expected="$(_registry_verify_expected "$name" "$record")" || return $?
  version="$(jq -r '.version' <<<"$expected")"
  tmp="$(mktemp -d -t dot-registry.XXXXXX)"
  trap 'rm -rf "${tmp:?}"' EXIT
  mkdir "$tmp/source"
  _registry_download_archive "$(jq -r '.archive_url' <<<"$expected")" "$tmp/module.tar.gz" \
    "$(jq -r '.sha256' <<<"$expected")" "$name@$version" || return $?
  _registry_archive_is_safe "$tmp/module.tar.gz" || return $?
  _registry_extract "$tmp/module.tar.gz" "$tmp/source" || return $?
  _registry_verify_files "$name" "$_REGISTRY_MODULE_ROOT" "$(_registry_data_dir)/$name/$version" || return $?
  ui_ok "$name" "v$version is what was published"
)

## _registry_verify [name] — one installed module, or all of them.
_registry_verify() {
  local record rc=0 found=0
  _registry_require_jq || return $?
  if [[ -n "${1:-}" ]]; then
    _registry_verify_module "$1"
    return
  fi
  for record in "$(_registry_data_dir)"/*/installed.json; do
    [[ -f "$record" ]] || continue
    found=1
    _registry_verify_module "$(basename "$(dirname "$record")")" || rc=1
  done
  [[ "$found" == 1 ]] || ui_info "registry" "no modules installed; dot cli list --available shows what there is"
  return "$rc"
}
