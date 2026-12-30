#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/cli/libexec/registry.sh; inherits set -euo pipefail
#
# `dot cli update [name]` and `dot cli remove <name>`, for the modules `dot
# cli install` put here. Both preview, and change something only with --yes.
#
# A file in $HOME belongs to a module while it is what the module installed.
# An update refuses a module whose files changed, except in ~/.config, which
# is yours to edit: a file edited there is kept as it is. A removal leaves
# every changed file, and an install saves what it replaces first
# (proofs/Dotfiles/Modules.lean).

[[ "${_DOT_REGISTRY_CHANGE_LOADED:-0}" == "1" ]] && return 0
_DOT_REGISTRY_CHANGE_LOADED=1

## _registry_change_args <verb> <arguments...> — set _CHANGE_NAME and
## _CHANGE_YES.
_registry_change_args() {
  local verb="$1" arg usage="dot cli $1 [<name>] [--yes|--dry-run]"
  [[ "$verb" != remove ]] || usage="dot cli remove <name> [--yes|--dry-run]"
  _CHANGE_NAME="" _CHANGE_YES=0
  shift
  for arg in "$@"; do
    case "$arg" in
      --yes | -y) _CHANGE_YES=1 ;;
      --dry-run | -n) _CHANGE_YES=0 ;;
      *)
        [[ -z "$_CHANGE_NAME" && "$arg" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]] || dot_usage_error "unexpected argument '$arg'" "$usage"
        _CHANGE_NAME="$arg"
        ;;
    esac
  done
  [[ "$verb" == update || -n "$_CHANGE_NAME" ]] || dot_usage_error "which module?" "$usage"
}

## _registry_change_open <name> — set _CHANGE_FOLDER and _CHANGE_VERSION of an
## installed module, and _CHANGE_ROOT, the copy dot kept of what it installed.
## _CHANGE_OLD and _CHANGE_NEW are where an update keeps the one it replaces
## and builds the other; the first without the module is an update that was
## killed between the two, and is put back.
_registry_change_open() {
  _CHANGE_FOLDER="$(_registry_data_dir)/$1"
  _CHANGE_OLD="$(_registry_data_dir)/.$1.old" _CHANGE_NEW="$(_registry_data_dir)/.$1.new"
  [[ -e "$_CHANGE_FOLDER" || ! -d "$_CHANGE_OLD" ]] || mv "$_CHANGE_OLD" "$_CHANGE_FOLDER" || return $?
  [[ -f "$_CHANGE_FOLDER/installed.json" ]] || {
    ui_err "$1" "not installed by dot; 'dot cli list' shows what is"
    return 1
  }
  _CHANGE_VERSION="$(jq -r '.version | strings' "$_CHANGE_FOLDER/installed.json" 2>/dev/null)" || _CHANGE_VERSION=""
  _CHANGE_ROOT="$_CHANGE_FOLDER/$_CHANGE_VERSION"
  [[ "$_CHANGE_VERSION" =~ ^[0-9][0-9A-Za-z.+-]*$ && -d "$_CHANGE_ROOT" ]] || {
    ui_err "$1" "the record of its install is damaged: $_CHANGE_FOLDER"
    return 1
  }
}

## _registry_change_targets <module root> — its targets below $HOME; fails on
## one that would lie outside it.
_registry_change_targets() {
  local target
  while IFS=$'\t' read -r _ target; do
    case "/$target/" in
      */../* | */./* | *//*)
        ui_err "registry" "unsafe path in the module: $(_registry_clean_stream <<<"$target")"
        return 1
        ;;
    esac
    printf '%s\n' "$target"
  done < <(_registry_module_targets "$1")
}

## _registry_change_edited <module root> — the targets that are not what the
## module installed. A module has only plain files, so a link is yours.
_registry_change_edited() {
  local rel target
  while IFS=$'\t' read -r rel target; do
    [[ ! -L "$HOME/$target" ]] && cmp -s "$1/$rel" "$HOME/$target" 2>/dev/null || printf '%s\n' "$target"
  done < <(_registry_module_targets "$1")
}

## _registry_has_line <text> <line>
_registry_has_line() { grep -qxF -e "$2" <<<"$1"; }

## _registry_above <target> — succeed when something of yours, a file or a
## link, is where a folder above <target> has to be.
_registry_above() {
  local up="$1"
  while [[ "$up" == */* ]]; do
    up="${up%/*}"
    [[ ! -L "$HOME/$up" && (-d "$HOME/$up" || ! -e "$HOME/$up") ]] || return 0
  done
  return 1
}

## _registry_in_the_way <name> <targets> <kept> — succeed, naming it, when
## chezmoi would have to delete a folder, or a link or file where a folder
## goes, to write one of <targets>; a folder in place of a kept one stays.
_registry_in_the_way() {
  local target found=1
  while IFS= read -r target; do
    [[ -n "$target" ]] || continue
    _registry_above "$target" ||
      { [[ -d "$HOME/$target" && ! -L "$HOME/$target" ]] && ! _registry_has_line "$3" "$target"; } || continue
    ui_err "$1" "something of yours is in the way of $(_registry_clean_stream <<<"$HOME/$target"); move it, then try again"
    found=0
  done <<<"$2"
  return "$found"
}

# --- install ------------------------------------------------------------------

## _registry_there <target> — something is there, a link to nothing too.
_registry_there() {
  [[ -n "$1" && (-e "$HOME/$1" || -L "$HOME/$1") ]]
}

## _registry_copy <target> <folder> — a copy of it below <folder>, as it is.
_registry_copy() {
  mkdir -p "$2/$(dirname "$1")" && cp -pP "$HOME/$1" "$2/$1"
}

## _registry_install_save <module root> <name> — a copy of every file the
## module replaces, in a new folder, which is named.
_registry_install_save() {
  local target folder="" replaced
  replaced="$(_registry_state_dir)/replaced"
  while IFS= read -r target; do
    _registry_there "$target" || continue
    if [[ -z "$folder" ]]; then
      mkdir -p "$replaced" && folder="$(mktemp -d "$replaced/$2.XXXXXX")" || return 1
    fi
    _registry_copy "$target" "$folder" || {
      ui_err "$2" "could not save $(_registry_clean_stream <<<"$HOME/$target"); nothing was replaced"
      return 1
    }
  done <<<"$(_registry_change_edited "$1")"
  [[ -z "$folder" ]] || ui_info "Saved" "the files this replaces are in $folder"
}

# --- remove -------------------------------------------------------------------

## _registry_other_records <name> — the records of the other modules. The one
## of a module whose update was killed between two steps is still in .old.
_registry_other_records() {
  local dir record module
  dir="$(_registry_data_dir)"
  for record in "$dir"/*/installed.json "$dir"/.*.old/installed.json; do
    [[ -f "$record" ]] || continue
    module="$(basename "$(dirname "$record")")"
    if [[ "$module" == .* ]]; then
      module="${module#.}" module="${module%.old}"
      [[ ! -e "$dir/$module" ]] || continue
    fi
    [[ "$module" == "$1" ]] || printf '%s\n' "$record"
  done
}

## _registry_shared <name> <target> — another installed module has it too, or
## its record does not say: only a list without it (jq's 1) is a no.
_registry_shared() {
  local record rc
  # A list, not < <( ): the first match ends this, and a writer would then
  # complain of a broken pipe.
  while IFS= read -r record; do
    [[ -n "$record" ]] || continue
    rc=0
    jq -e --arg f "$HOME/$2" 'if (.files | type) == "array" then .files | index($f) else error end' \
      "$record" >/dev/null 2>&1 || rc=$?
    [[ "$rc" == 1 ]] || return 0
  done <<<"$(_registry_other_records "$1")"
  return 1
}

## _registry_remove_plan <name> <targets> — "remove|keep|gone<TAB>target".
_registry_remove_plan() {
  local target edited
  edited="$(_registry_change_edited "$_CHANGE_ROOT")"
  while IFS= read -r target; do
    if [[ ! -e "$HOME/$target" && ! -L "$HOME/$target" ]]; then
      printf 'gone\t%s\n' "$target"
    elif _registry_has_line "$edited" "$target"; then
      printf 'changed\t%s\n' "$target"
    elif _registry_shared "$1" "$target"; then
      printf 'shared\t%s\n' "$target"
    else
      printf 'remove\t%s\n' "$target"
    fi
  done <<<"$2"
}

## _registry_remove_show <plan>
_registry_remove_show() {
  local what target
  while IFS=$'\t' read -r what target; do
    target="$(_registry_clean_stream <<<"$HOME/$target")"
    case "$what" in
      remove) ui_info "Remove" "$target" ;;
      changed) ui_warn "Keep" "$target: it is not what the module installed" ;;
      shared) ui_warn "Keep" "$target: another module has it too" ;;
      *) ui_info "Gone" "$target" ;;
    esac
  done <<<"$1"
}

_registry_remove() {
  local targets plan what target
  _registry_require_jq || return $?
  _registry_change_args remove "$@"
  _registry_change_open "$_CHANGE_NAME" || return $?
  targets="$(_registry_change_targets "$_CHANGE_ROOT")" || return $?
  plan="$(_registry_remove_plan "$_CHANGE_NAME" "$targets")"
  ui_section "Remove $_CHANGE_NAME@$_CHANGE_VERSION"
  _registry_remove_show "$plan"
  if [[ "$_CHANGE_YES" != 1 ]]; then
    ui_info "Preview only" "rerun with --yes to remove it"
    return 0
  fi
  # The record goes last: a removal that stops half-way can be run again.
  while IFS=$'\t' read -r what target; do
    [[ "$what" != remove ]] || rm -f -- "${HOME:?}/$target" || {
      ui_err "$_CHANGE_NAME" "could not remove ~/$target; the rest is as it was"
      return 1
    }
  done <<<"$plan"
  # The left-over copy first: without the module it would be put back.
  rm -rf -- "${_CHANGE_OLD:?}" "${_CHANGE_NEW:?}" && rm -rf -- "${_CHANGE_FOLDER:?}" || return $?
  ui_ok "Removed" "$_CHANGE_NAME@$_CHANGE_VERSION"
}

# --- update -------------------------------------------------------------------

## _registry_older <a> <b> — a's MAJOR.MINOR.PATCH is below b's, or the same
## and only a is a pre-release (1.2.0-rc1 comes before 1.2.0).
_registry_older() {
  awk -v a="${1%%[-+]*}" -v b="${2%%[-+]*}" -v early="$([[ "${1%%+*}" == *-* && "${2%%+*}" != *-* ]] && echo 1)" 'BEGIN {
    split(a, x, "."); split(b, y, ".")
    for (i = 1; i <= 3; i++) if (x[i] + 0 != y[i] + 0) exit !(x[i] + 0 < y[i] + 0)
    exit early != 1
  }'
}

## _registry_update_wanted <name> <version> — succeed when <version> is the
## one to go to; otherwise say why not.
_registry_update_wanted() {
  if [[ "$2" == "$_CHANGE_VERSION" ]]; then
    ui_ok "$1" "v$2 is the newest"
  elif _registry_older "$2" "$_CHANGE_VERSION"; then
    ui_info "$1" "v$_CHANGE_VERSION is newer than the registry's v$2"
  else
    return 0
  fi
  return 1
}

## _registry_update_intact <name> — succeed when the module is what dot
## installed; set _CHANGE_KEEP to its edited files in ~/.config.
_registry_update_intact() {
  local target rc=0
  _registry_proof_archive "$_CHANGE_FOLDER" || return $?
  _CHANGE_KEEP=""
  while IFS= read -r target; do
    case "$target" in
      "") ;;
      .config/*) _CHANGE_KEEP="$_CHANGE_KEEP$target"$'\n' ;;
      *)
        ui_err "$1" "changed or missing: $(_registry_clean_stream <<<"$HOME/$target")"
        rc=1
        ;;
    esac
  done <<<"$(_registry_change_edited "$_CHANGE_ROOT")"
  [[ "$rc" == 0 ]] || ui_info "Not updated" "'dot cli install $1 --yes' puts the module's files back"
  return "$rc"
}

## _registry_update_clash <new root> <old targets> — succeed, naming it, when
## a file the new version adds is there already with other content.
_registry_update_clash() {
  local target found=1
  while IFS= read -r target; do
    [[ -n "$target" && (-e "$HOME/$target" || -L "$HOME/$target") ]] || continue
    ! _registry_has_line "$2" "$target" || continue
    ui_err "$_CHANGE_NAME" "the new version adds a file you already have: $(_registry_clean_stream <<<"$HOME/$target")"
    found=0
  done <<<"$(_registry_change_edited "$1")"
  return "$found"
}

## _registry_update_fetch <name> <version> <metadata> <scratch> — download,
## check and unpack; set _REGISTRY_MODULE_ROOT.
_registry_update_fetch() {
  mkdir -p "$4/source" "$4/saved" || return $?
  _registry_download_archive "$(jq -r '.archive_url' <<<"$3")" "$4/module.tar.gz" \
    "$(jq -r '.sha256' <<<"$3")" "$1@$2" || return $?
  _registry_archive_is_safe "$4/module.tar.gz" || return $?
  _registry_extract "$4/module.tar.gz" "$4/source"
}

## _registry_update_save <targets> <store> — copy the files an update may
## touch, and list in <store>.new those that are not there yet. A folder in
## place of one is kept, so nothing touches it.
_registry_update_save() {
  local target
  : >"$2.new"
  while IFS= read -r target; do
    [[ -n "$target" && (! -d "$HOME/$target" || -L "$HOME/$target") ]] || continue
    if _registry_there "$target"; then
      _registry_copy "$target" "$2" || return 1
    else
      printf '%s\n' "$target" >>"$2.new"
    fi
  done <<<"$1"
}

## _registry_update_put_back <store> <target> — the saved file, if the one
## there is not it.
_registry_update_put_back() {
  cmp -s "$1/$2" "$HOME/$2" && return 0
  mkdir -p "$HOME/$(dirname "$2")" && rm -f -- "${HOME:?}/$2" && cp -pP "$1/$2" "$HOME/$2"
}

## _registry_update_undo <store> — $HOME and the module's folder as they were.
_registry_update_undo() {
  local target rc=0
  while IFS= read -r target; do
    rm -f -- "${HOME:?}/$target" || rc=1
  done <"$1.new"
  while IFS= read -r target; do
    _registry_update_put_back "$1" "$target" || rc=1
  done < <(cd "$1" && find . ! -type d | sed 's|^\./||')
  if [[ -d "$_CHANGE_OLD" ]]; then
    { rm -rf -- "${_CHANGE_FOLDER:?}" && mv "$_CHANGE_OLD" "$_CHANGE_FOLDER"; } || rc=1
  fi
  return "$rc"
}

## _registry_update_write <new root> <scratch> — write the new version's
## files, but for those kept, and see that they are there.
_registry_update_write() {
  local rel target
  cp -R "$1" "$2/apply" || return 1
  while IFS=$'\t' read -r rel target; do
    ! _registry_has_line "$_CHANGE_KEEP" "$target" || rm -f -- "${2:?}/apply/$rel" || return 1
  done < <(_registry_module_targets "$1")
  _registry_apply "$2/apply" "$2" || return 1
  while IFS= read -r target; do
    [[ -z "$target" ]] || _registry_has_line "$_CHANGE_KEEP" "$target" || return 1
  done <<<"$(_registry_change_edited "$1")"
}

## _registry_update_drop <new targets> <old targets> — delete the files the
## new version no longer has, but for those kept or another module's.
_registry_update_drop() {
  local target
  while IFS= read -r target; do
    if _registry_has_line "$1"$'\n'"$_CHANGE_KEEP" "$target" || _registry_shared "$_CHANGE_NAME" "$target"; then
      continue
    fi
    rm -f -- "${HOME:?}/$target" || return 1
  done <<<"$2"
}

## _registry_update_swap <metadata> <new root> <scratch> — put the new
## version's record, copy and proof in place of the old one's.
_registry_update_swap() {
  local staged="$_CHANGE_NEW" version
  version="$(jq -r '.version' <<<"$1")"
  { rm -rf -- "${staged:?}" "${_CHANGE_OLD:?}" && mkdir -p "$staged"; } || return 1
  _registry_installed_record "$1" "$2" >"$staged/installed.json" || return 1
  cp -R "$2" "$staged/$version" || return 1
  _registry_keep_proof "$3/module.tar.gz" "$staged" || return 1
  mv "$_CHANGE_FOLDER" "$_CHANGE_OLD" || return 1
  mv "$staged" "$_CHANGE_FOLDER"
}

## _registry_update_end <scratch> — the subshell's EXIT trap: an update that
## did not get to its end, by a failure or a signal, is undone.
_registry_update_end() {
  local rc=$?
  trap - EXIT
  if [[ "$_CHANGE_STATE" == changing ]]; then
    [[ "$rc" != 0 ]] || rc=1
    if _registry_update_undo "$1/saved"; then
      ui_err "$_CHANGE_NAME" "not updated; v$_CHANGE_VERSION is back as it was"
    else
      ui_err "$_CHANGE_NAME" "not updated, and not every file could be put back; the old ones are in $1/saved"
      exit "$rc"
    fi
  fi
  # What is left over harms nothing, and the next update deletes it.
  rm -rf -- "${_CHANGE_NEW:?}" "${_CHANGE_OLD:?}" "${1:?}" || ui_warn "$_CHANGE_NAME" "could not delete its working files"
  exit "$rc"
}

## _registry_update_preview <archive> <new root> <new targets> <old targets>
_registry_update_preview() {
  local target
  _registry_preview "$1" "$2"
  while IFS= read -r target; do
    _registry_has_line "$3" "$target" || ui_info "No longer in it" "$(_registry_clean_stream <<<"$HOME/$target")"
  done <<<"$4"
  while IFS= read -r target; do
    [[ -z "$target" ]] || ui_warn "Kept as you edited it" "$(_registry_clean_stream <<<"$HOME/$target")"
  done <<<"$_CHANGE_KEEP"
}

## _registry_update_apply <metadata> <new targets> <old targets> <scratch> —
## from here to its end the EXIT trap undoes what was done.
_registry_update_apply() {
  _registry_update_save "$3"$'\n'"$2" "$4/saved" || return 1
  _CHANGE_STATE=changing
  _registry_update_write "$_REGISTRY_MODULE_ROOT" "$4" || return 1
  _registry_update_drop "$2" "$3" || return 1
  _registry_update_swap "$1" "$_REGISTRY_MODULE_ROOT" "$4" || return 1
  _CHANGE_STATE=changed
}

## _registry_update_to <name> <version> <metadata> <scratch> — fetch, preview
## and, with --yes, apply.
_registry_update_to() {
  local old new
  _registry_update_fetch "$@" || return $?
  old="$(_registry_change_targets "$_CHANGE_ROOT")" || return $?
  new="$(_registry_change_targets "$_REGISTRY_MODULE_ROOT")" || return $?
  ! _registry_update_clash "$_REGISTRY_MODULE_ROOT" "$old" || return 1
  ! _registry_in_the_way "$1" "$new" "$_CHANGE_KEEP" || return 1
  _registry_update_preview "$4/module.tar.gz" "$_REGISTRY_MODULE_ROOT" "$new" "$old"
  if [[ "$_CHANGE_YES" != 1 ]]; then
    ui_info "Preview only" "v$_CHANGE_VERSION to v$2; rerun with --yes to update"
    return 0
  fi
  _registry_update_apply "$3" "$new" "$old" "$4" || return $?
  ui_ok "Updated" "$1 from v$_CHANGE_VERSION to v$2"
}

## _registry_update_module <name> — in a subshell, so its trap is its own.
_registry_update_module() (
  _CHANGE_NAME="$1" _CHANGE_STATE=reading
  _registry_change_open "$1" || return $?
  metadata="$(_registry_module_metadata "$1")" || return $?
  version="$(jq -r '.version' <<<"$metadata")"
  _registry_update_wanted "$1" "$version" || return 0
  _registry_update_intact "$1" || return $?
  tmp="$(mktemp -d -t dot-registry.XXXXXX)" || return $?
  trap '_registry_update_end "$tmp"' EXIT
  _registry_update_to "$1" "$version" "$metadata" "$tmp"
)

_registry_update() {
  local record rc=0 found=0
  _registry_require_jq || return $?
  _registry_change_args update "$@"
  if [[ -n "$_CHANGE_NAME" ]]; then
    _registry_update_module "$_CHANGE_NAME"
    return
  fi
  for record in "$(_registry_data_dir)"/*/installed.json; do
    [[ -f "$record" ]] || continue
    found=1
    _registry_update_module "$(basename "$(dirname "$record")")" || rc=1
  done
  [[ "$found" == 1 ]] || ui_info "registry" "no modules installed; dot cli list --available shows what there is"
  return "$rc"
}
