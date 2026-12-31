#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by ai-provision.sh; inherits set -euo pipefail. Bash 3.2 compatible.
# `dot ai update`: every installed roster tool, by the route that installs it
# (ai_install_method), so install and update never disagree.
#
#   mise    the newest release on the pinned major that clears mise's
#           release-age gate (_ai_latest) becomes the pin: [ai_tools] and
#           mise's conf.d move together in the dotfiles checkout, conf.d is
#           deployed, then `mise install` installs it. The checkout's change
#           is yours to commit; other hosts get it with the next release.
#           Without a checkout, as when mise installed the dotfiles, the
#           release becomes your own pin (`mise use -g`). dot notes that it
#           made it, and drops it when the dotfiles pin that release or a
#           newer one (install/migrate/retire-mise-tools.sh).
#   native  the same verified installer `dot ai install` runs, again: each
#           installs the vendor's current release.

[[ -n "${_DOT_AI_UPDATE_LOADED:-}" ]] && return 0
_DOT_AI_UPDATE_LOADED=1

_AI_CONF_D_TARGET=".config/mise/conf.d/00-dotfiles.toml"
_AI_CONF_D_SOURCE="defaults/dot_config/mise/conf.d/00-dotfiles.toml"

# _ai_pin_checkout: the dotfiles git checkout pins are written in: chezmoi's
# source when it is one, else $DOTFILES_DEV_DIR when you name one. ~/.dotfiles
# is not guessed at: beside a mise install it is an old checkout, and deploying
# its conf.d would take every other tool back to that release's versions.
_ai_pin_checkout() {
  local root
  root="$(chezmoi source-path 2>/dev/null)" || root=""
  root="${root%/defaults}"
  if [[ -z "$root" ]] || ! git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    root="${DOTFILES_DEV_DIR:-}"
    [[ -n "$root" ]] || return 1
    git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 1
  fi
  printf '%s\n' "$root"
}

# _ai_pin_rewrite <file> <[table]> <key> <version>: set <key>'s version in
# <table> (a plain string or an inline table's version), atomically; 1 when
# the key is not there.
_ai_pin_rewrite() {
  local tmp
  tmp="$(mktemp "$1.XXXXXX")" || return 1
  if cp -p "$1" "$tmp" && awk -v table="$2" -v key="$3" -v v="$4" '
    /^\[/ { on = ($0 == table) }
    on && !done && $2 == "=" {
      k = $1; gsub(/"/, "", k)
      if (k == key) {
        if (match($0, /version = "[^"]*"/)) $0 = substr($0, 1, RSTART - 1) "version = \"" v "\"" substr($0, RSTART + RLENGTH)
        else sub(/= "[^"]*"/, "= \"" v "\"")
        done = 1
      }
    }
    { print }
    END { exit !done }' "$1" >"$tmp"; then
    mv "$tmp" "$1"
  else
    rm -f "$tmp"
    return 1
  fi
}

# _ai_conf_d_deploy <checkout>: write mise's conf.d from <checkout>, so the
# deployed pin is the one just moved (`mise install` installs it; a stale
# conf.d would send the install to `mise use -g`).
_ai_conf_d_deploy() {
  local -a source=()
  [[ "$(chezmoi source-path 2>/dev/null)" == "$1/defaults" ]] || source=(--source "$1")
  chezmoi apply --force --no-tty ${source[@]+"${source[@]}"} "$HOME/$_AI_CONF_D_TARGET"
}

# _ai_pin_write <checkout> <package> <version>: the pin in conf.d, deployed,
# and last in [ai_tools], which says what is pinned: a move that was killed on
# the way is made again by the next update (proofs/Dotfiles/AiTools.lean).
_ai_pin_write() {
  _ai_pin_rewrite "$1/$_AI_CONF_D_SOURCE" "[tools]" "$2" "$3" &&
    _ai_conf_d_deploy "$1" >/dev/null &&
    _ai_pin_rewrite "$1/defaults/.chezmoidata.toml" "[ai_tools]" "$2" "$3"
}

# _ai_pin_move <package> <from> <to>: move a pin in the checkout and deploy
# it. 0 moved; 1 failed, and what was written is put back; 3 no checkout to
# move it in.
_ai_pin_move() {
  local checkout kept rc=0
  checkout="$(_ai_pin_checkout)" || return 3
  kept="$(mktemp "${TMPDIR:-/tmp}/dot-pins.XXXXXX")" || return 1
  if ! cp "$checkout/$_AI_CONF_D_SOURCE" "$kept"; then
    rc=1
  elif ! _ai_pin_write "$checkout" "$1" "$3"; then
    rc=1
    cat "$kept" >"$checkout/$_AI_CONF_D_SOURCE" || ui_err "$1" "could not put $checkout/$_AI_CONF_D_SOURCE back"
    _ai_conf_d_deploy "$checkout" >/dev/null 2>&1 || true
  fi
  rm -f "$kept"
  [[ "$rc" == 0 ]] || return "$rc"
  ui_info "Pin" "$1 $2 -> $3 (in $checkout: commit it)"
  _AI_PINS_FROM="" # [ai_tools] changed: read it again
}

# The pins that dot made in mise's global config, one package per line.
_ai_own_pins() { printf '%s' "${XDG_STATE_HOME:-$HOME/.local/state}/dot/ai/own-pins"; }

# _ai_own_pin_note <package>: note that its global pin is dot's.
_ai_own_pin_note() {
  local file
  file="$(_ai_own_pins)"
  grep -qxF "$1" "$file" 2>/dev/null && return 0
  mkdir -p "${file%/*}" && printf '%s\n' "$1" >>"$file"
}

# _ai_drop_global_pin <package>: remove a `mise use -g` pin from mise's global
# config. The installs are kept.
_ai_drop_global_pin() {
  local global
  global="$(_ai_mise_global)"
  [[ -n "$(_ai_own_version "$1")" ]] || return 0
  (cd "$HOME" && mise unuse -g --no-prune "$1") >/dev/null 2>&1 ||
    ui_warn "$1" "pinned in $global too, which outranks conf.d: mise unuse -g $1"
}

# _ai_update_from <package> <checkout>: the pin an update starts from: the
# dotfiles' in a checkout, else the one in effect.
_ai_update_from() {
  if [[ "$2" == yes ]]; then _ai_pinned_version "$1"; else _ai_effective_pin "$1"; fi
}

# _ai_update_settle <from> <latest>: sets _AI_SAYS, what ai_update_report
# prints of the update (proofs/Dotfiles/AiTools.lean); 0 when the pin moves.
_ai_update_settle() {
  _AI_SAYS="unknown $1"
  [[ -n "$2" ]] || return 1
  _AI_SAYS="current $1"
  _ai_version_newer "$2" "$1" || return 1
  _AI_SAYS="moved $1 -> $2"
}

# _ai_update_mise <package>: install the newest gated release and make it the
# pin: the dotfiles' in a checkout, else your own.
_ai_update_mise() {
  local key="${1%%\[*}" from latest checkout=no
  ! _ai_pin_checkout >/dev/null || checkout=yes
  from="$(_ai_update_from "$1" "$checkout")"
  [[ -n "$from" ]] || {
    ui_warn "$key" "no pinned version in [ai_tools] (defaults/.chezmoidata.toml)"
    return 1
  }
  latest="$(_ai_latest "$key" "$from")"
  if ! _ai_update_settle "$from" "$latest"; then
    _ai_mise_install "$1@$from"
  elif [[ "$checkout" == yes ]]; then
    _ai_pin_move "$key" "$from" "$latest" && _ai_mise_install "$1@$latest"
  else
    _ai_mise_install "$1@$latest" && _ai_own_pin_note "$key"
  fi
}

# ai_update_tool <bin>: update one installed tool. 0 updated (or current),
# 1 failed, 2 no route (or its prerequisite is missing).
ai_update_tool() {
  local method
  _AI_SAYS=""
  method="$(ai_install_method "$1")" || return 2
  case "$method" in
    native:*)
      command -v curl >/dev/null 2>&1 || return 2
      _ai_native_install "${method#native:}" "$1" && _ai_tool_present "$1"
      ;;
    mise:*)
      command -v mise >/dev/null 2>&1 || return 2
      _ai_update_mise "${method#mise:}"
      ;;
  esac
}

# ai_update_report <bin> <status>: one line per tool's outcome. A native
# installer does not say which release it installed.
ai_update_report() {
  case "$2${_AI_SAYS:+:$_AI_SAYS}" in
    0:moved*) ui_ok "$1" "updated: ${_AI_SAYS#* }" ;;
    0:current*) ui_ok "$1" "up to date (${_AI_SAYS#* })" ;;
    0:unknown*) ui_warn "$1" "${_AI_SAYS#* } stays: mise did not say which release is the newest" ;;
    0) ui_ok "$1" "the vendor's current release is installed" ;;
    2*) ui_warn "$1" "skipped — no installer or prerequisite here" ;;
    *) ui_err "$1" "update failed" ;;
  esac
}

# ai_update_todo <all|tool>: fill the caller's todo with the installed roster
# tools (agents and suite tools) to update, none when none is installed.
# Returns 1, having said why, when the tool you named cannot be updated.
ai_update_todo() {
  local b
  if [[ "$1" != all ]]; then
    b="$(ai_roster_bin "$1")" || {
      ui_err "$1" "not a roster tool: dot ai list"
      return 1
    }
    _ai_tool_present "$b" || _ai_tool_dangling "$b" || {
      ui_warn "$b" "not installed — dot ai install $1"
      return 1
    }
    todo=("$b")
    return 0
  fi
  for b in "${AI_ROSTER_BINS[@]}" "${AI_ROSTER_ECO_BINS[@]}"; do
    if _ai_tool_present "$b" || _ai_tool_dangling "$b"; then
      todo+=("$b")
    fi
  done
  [[ ${#todo[@]} -gt 0 ]] || {
    ui_info "AI roster" "nothing installed to update — dot ai install"
  }
}
