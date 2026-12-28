#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/secret/libexec/secrets.sh; inherits set -euo pipefail.
#
# `dot secret status` and `dot secret key list`: what holds the secrets and
# which keys there are, never a value. A private
# key is only looked at far enough to know that it is one (its first line);
# types and fingerprints come from the public halves.

# shellcheck source=../../../../lib/dot/log.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"

# _inv_json ARG USAGE: set JSON from a command's one optional argument.
_inv_json() {
  case "$1" in
    --json | -j) JSON=1 ;;
    "") JSON=0 ;;
    *) dot_usage_error "unexpected argument '$1'" "$2" ;;
  esac
}

_inv_bool() { if [[ "$1" == yes ]]; then printf 'true'; else printf 'false'; fi; }
_inv_or_null() { if [[ -n "$1" ]]; then _dot_json_str "$1"; else printf 'null'; fi; }

_inv_has_age() { has_command age && has_command age-keygen; }

# _inv_provider_ready PROVIDER: true when PROVIDER can store and read here;
# WHY says what it uses, or what it needs.
_inv_provider_ready() {
  local ready=1
  case "$1" in
    macos-keychain)
      WHY="the login keychain"
      has_command security || ready=0 WHY="needs macOS's security command"
      ;;
    pass)
      WHY="${PASSWORD_STORE_DIR:-$HOME/.password-store}"
      [[ -f "$WHY/.gpg-id" ]] || ready=0 WHY="no password store at $WHY: pass init <gpg-id>"
      has_command pass || ready=0 WHY="pass is not installed"
      ;;
    plain-enc)
      WHY="$DOT_SECRETS_STORE_DIR"
      [[ -f "$DOT_SECRETS_AGE_KEY" ]] || ready=0 WHY="no age key: dot secret init"
      _inv_has_age || ready=0 WHY="age is not installed"
      ;;
    none) ready=0 WHY="nothing here can hold a secret: dot secret init" ;;
    *) ready=0 WHY="dot has no such provider" ;;
  esac
  ((ready))
}

# _inv_names: the names of the stored secrets, one a line. Unlike
# dot_secrets_index_list it creates nothing.
_inv_names() {
  [[ ! -f "$DOT_SECRETS_INDEX_FILE" ]] || awk 'NF > 0' "$DOT_SECRETS_INDEX_FILE" | sort -u
}

# _inv_age_key: absent, private (only you can read it) or exposed.
_inv_age_key() {
  local mode
  if [[ ! -f "$DOT_SECRETS_AGE_KEY" ]]; then
    printf 'absent'
    return 0
  fi
  mode="$(stat -c %a "$DOT_SECRETS_AGE_KEY" 2>/dev/null || stat -f %OLp "$DOT_SECRETS_AGE_KEY" 2>/dev/null)" || mode=""
  if [[ "$mode" == [4-7]00 ]]; then printf 'private'; else printf 'exposed'; fi
}

# _inv_age_row: the age key that decrypts this setup's files.
_inv_age_row() {
  case "$(_inv_age_key)" in
    private) ui_ok "Age key" "$DOT_SECRETS_AGE_KEY" ;;
    exposed) ui_warn "Age key" "others can read $DOT_SECRETS_AGE_KEY: chmod 600 it" ;;
    *) ui_info "Age key" "none: dot secret init" ;;
  esac
}

# _inv_is_private FILE: FILE's first line opens a private key.
_inv_is_private() {
  local line=""
  [[ -f "$1" && -r "$1" ]] || return 1
  IFS= read -r line 2>/dev/null <"$1" || true
  [[ "$line" == "-----BEGIN "*"PRIVATE KEY-----"* ]]
}

# _inv_signing_key: the key git signs with, as the base64 word of its public
# half or as the path git has; empty when git signs with no SSH key.
_inv_signing_key() {
  local key
  has_command git || return 0
  [[ "$(git -C "$HOME" config --global gpg.format 2>/dev/null || true)" == ssh ]] || return 0
  key="$(git -C "$HOME" config --global --type=path user.signingkey 2>/dev/null || true)"
  key="${key#key::}"
  case "$key" in
    ssh-* | ecdsa-* | sk-*) awk '{ print $2 }' <<<"$key" ;;
    *) printf '%s' "${key%.pub}" ;;
  esac
}

# _inv_key_row PATH SIGNING: "name|type|fingerprint|private half|signs" for
# the key pair at PATH (the private half's path, whether or not it is there).
_inv_key_row() {
  local type="" blob="" print="" private=no signs=no
  ! _inv_is_private "$1" || private=yes
  if [[ -f "$1.pub" ]]; then
    read -r type blob _ <"$1.pub" || true
    [[ "$type" =~ ^[a-z0-9@.-]+$ ]] || type="" blob=""
    print="$(ssh-keygen -lf "$1.pub" 2>/dev/null | awk '{ print $2 }' || true)"
  fi
  [[ -z "$2" || ("$2" != "$1" && "$2" != "$blob") ]] || signs=yes
  printf '%s|%s|%s|%s|%s\n' "${1##*/}" "$type" "$print" "$private" "$signs"
}

# _inv_keys: a row for each SSH key in ~/.ssh. Certificates are left out:
# `dot secret cert list` has them.
_inv_keys() {
  local file signing
  signing="$(_inv_signing_key)"
  for file in "$HOME/.ssh"/*; do
    case "$file" in
      *-cert.pub) ;;
      *.pub) _inv_key_row "${file%.pub}" "$signing" ;;
      *) [[ -f "$file.pub" ]] || ! _inv_is_private "$file" || _inv_key_row "$file" "$signing" ;;
    esac
  done
}

# _inv_keys_json ROWS
_inv_keys_json() {
  local name type print private signs sep=""
  printf '{"schema":"secret/keys.v1","age_key":"%s","keys":[' "$(_inv_age_key)"
  while IFS='|' read -r name type print private signs; do
    [[ -n "$name" ]] || continue
    printf '%s{"name":%s,"type":%s,"fingerprint":%s,"private_half":%s,"signs_commits":%s}' "$sep" \
      "$(_dot_json_str "$name")" "$(_inv_or_null "$type")" "$(_inv_or_null "$print")" \
      "$(_inv_bool "$private")" "$(_inv_bool "$signs")"
    sep=","
  done <<<"$1"
  printf ']}\n'
}

# _inv_keys_text ROWS
_inv_keys_text() {
  local name type print private signs note
  ui_table_begin "SSH key" "Type" "Fingerprint" "Notes"
  while IFS='|' read -r name type print private signs; do
    note=""
    [[ "$signs" != yes ]] || note="signs commits"
    [[ "$private" == yes ]] || note="${note:+$note, }private half not here"
    [[ -n "$type" ]] || note="${note:+$note, }no public half"
    ui_table_add "$name" "${type:--}" "${print:-unknown}" "$note"
  done <<<"$1"
  ui_table_end
}

# cmd_secrets_key_list [--json]
cmd_secrets_key_list() {
  local JSON rows
  _inv_json "${1:-}" "dot secret key list [--json]"
  rows="$(_inv_keys)"
  if ((JSON)); then
    _inv_keys_json "$rows"
    return 0
  fi
  if [[ -n "$rows" ]]; then _inv_keys_text "$rows"; else ui_info "SSH keys" "none in ~/.ssh"; fi
  _inv_age_row
}

# cmd_secrets_status CHOSEN-BY [--json]: 0 when the provider can be used, else 1.
cmd_secrets_status() {
  local JSON WHY provider from="$1" ready=no secrets keys cert=no
  _inv_json "${2:-}" "dot secret status [--json]"
  provider="$(dot_secrets_provider)"
  ! _inv_provider_ready "$provider" || ready=yes
  secrets="$(_inv_names | awk 'END { print NR }')"
  keys="$(_inv_keys | awk 'END { print NR }')"
  [[ ! -f "$HOME/.ssh/id_ed25519-cert.pub" ]] || cert=yes
  if ((JSON)); then
    printf '{"schema":"secret/status.v1","provider":%s,"chosen_by":"%s","ready":%s,"detail":%s,' \
      "$(_dot_json_str "$provider")" "$from" "$(_inv_bool "$ready")" "$(_dot_json_str "$WHY")"
    printf '"secrets":%d,"ssh_keys":%d,"ssh_certificate":%s,"age_key":"%s"}\n' \
      "$secrets" "$keys" "$(_inv_bool "$cert")" "$(_inv_age_key)"
  else
    ui_header "Secrets"
    if [[ "$ready" == yes ]]; then ui_ok "Provider" "$provider: $WHY"; else ui_fail "Provider" "$provider: $WHY"; fi
    ui_info "Chosen by" "$from"
    ui_info "Secrets" "$secrets (dot secret list)"
    ui_info "SSH keys" "$keys (dot secret key list)"
    ui_info "Certificate" "$([[ "$cert" == yes ]] && echo "one (dot secret cert list)" || echo none)"
    _inv_age_row
  fi
  [[ "$ready" == yes ]]
}
