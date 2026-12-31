#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
set -euo pipefail

# ssh-cert.sh — Short-lived SSH certificate management
#
# Supports step-ca (Smallstep) and ssh-keygen-based CA workflows.
# Short-lived certificates reduce the blast radius of key compromise
# by expiring automatically (default: 16 hours).
#
# Usage:
#   dot secret cert new [--ttl 16h] [--principal user]
#   dot secret cert list
#   dot secret cert remove

# ---------- configuration -------------------------------------------------- #

SSH_DIR="${HOME}/.ssh"
CERT_FILE="${SSH_DIR}/id_ed25519-cert.pub"
KEY_FILE="${SSH_DIR}/id_ed25519"
DEFAULT_TTL="${SSH_CERT_TTL:-16h}"
DEFAULT_PRINCIPAL="${SSH_CERT_PRINCIPAL:-${USER:-$(id -un)}}"
CA_URL="${SSH_CERT_CA_URL:-}"
CA_PROVISIONER="${SSH_CERT_CA_PROVISIONER:-}"

# ---------- helpers -------------------------------------------------------- #

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
ui_init

info() { ui_info "ssh-cert" "$*"; }
warn() { ui_warn "ssh-cert" "$*"; }
error() {
  ui_err "ssh-cert" "$*"
  exit 1
}

check_key() {
  if [[ ! -f "$KEY_FILE" ]]; then
    error "SSH key not found at $KEY_FILE. Generate one with: ssh-keygen -t ed25519"
  fi
}

# ---------- issue ---------------------------------------------------------- #

_ssh_cert_ca_help() {
  warn "No step-ca configured and no local CA key found."
  cat <<'EOF'

To use short-lived SSH certificates, choose one of:

  Option A: Smallstep step-ca (recommended for production)
    1. Install: brew install step / sudo pacman -S step-cli step-ca
    2. Initialize CA: step ca init --name 'My CA' --provisioner admin
    3. Start CA: step-ca $(step path)/config/ca.json
    4. Configure: export SSH_CERT_CA_URL=https://ca.example.com
    5. Run: dot secret cert new

  Option B: Local CA key (for development/testing)
    1. Generate CA: ssh-keygen -t ed25519 -f ~/.ssh/ca_key -C 'local-ca'
    2. Run: dot secret cert new

  Environment variables:
    SSH_CERT_CA_URL         step-ca server URL
    SSH_CERT_CA_PROVISIONER step-ca provisioner name
    SSH_CERT_TTL            Certificate lifetime (default: 16h)
    SSH_CERT_PRINCIPAL      Certificate principal (default: $USER)
EOF
}

# cert_signer: who signs and revokes here. "step" is the CA at $CA_URL, "local"
# the CA key in ~/.ssh, "none" neither. A CA that is named and cannot be asked
# ("no-step") is never replaced by the local key.
# Modelled in proofs/Dotfiles/Cert.lean.
cert_signer() {
  if [[ -n "$CA_URL" ]]; then
    if command -v step >/dev/null 2>&1; then echo step; else echo no-step; fi
  elif [[ -f "${SSH_DIR}/ca_key" ]]; then
    echo local
  else
    echo none
  fi
}

# _issue_with_step TTL PRINCIPAL: step-ca (Smallstep), preferred for production.
_issue_with_step() {
  info "Requesting certificate from step-ca ($CA_URL)..."
  local step_args=(ssh certificate "$2" "$KEY_FILE"
    --sign
    --not-after "$1"
    --ca-url "$CA_URL"
    --force
  )
  if [[ -n "$CA_PROVISIONER" ]]; then
    step_args+=(--provisioner "$CA_PROVISIONER")
  fi
  step "${step_args[@]}"
  info "Certificate issued:"
  step ssh inspect "$CERT_FILE"
}

# _issue_with_local_key TTL PRINCIPAL: a CA key in ~/.ssh, for dev and testing.
_issue_with_local_key() {
  local ca_key="${SSH_DIR}/ca_key"
  info "Signing with local CA key ($ca_key)..."
  info "TTL: $1, Principal: $2"
  ssh-keygen \
    -s "$ca_key" \
    -I "${2}@$(hostname)-$(date +%s)" \
    -n "$2" \
    -V "-${1}:+${1}" \
    "${KEY_FILE}.pub"

  info "Certificate issued:"
  ssh-keygen -L -f "$CERT_FILE"
  info "Expires automatically after $1"
}

cmd_issue() {
  local ttl="$DEFAULT_TTL"
  local principal="$DEFAULT_PRINCIPAL"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --ttl)
        ttl="$2"
        shift 2
        ;;
      --principal)
        principal="$2"
        shift 2
        ;;
      *) error "Unknown option: $1" ;;
    esac
  done

  check_key

  case "$(cert_signer)" in
    step) _issue_with_step "$ttl" "$principal" ;;
    local) _issue_with_local_key "$ttl" "$principal" ;;
    no-step) error "SSH_CERT_CA_URL is set, and step is not installed: nothing was signed. Install step, or unset it to use a local CA key" ;;
    *)
      _ssh_cert_ca_help
      return 1
      ;;
  esac
}

# ---------- status --------------------------------------------------------- #

cmd_status() {
  if [[ ! -f "$CERT_FILE" ]]; then
    info "No SSH certificate found at $CERT_FILE"
    return 0
  fi

  info "Current certificate:"
  ssh-keygen -L -f "$CERT_FILE"

  local valid
  valid=$(ssh-keygen -L -f "$CERT_FILE" 2>/dev/null | sed -n 's/^ *Valid: //p')
  [[ -z "$valid" ]] || check_expiry "$valid"
}

# check_expiry VALIDITY: VALIDITY is what ssh-keygen prints after "Valid:",
# "from A to B", "before B", "after A" or "forever".
check_expiry() {
  local valid_to="${1##* }" expiry_epoch now_epoch
  case "$1" in
    forever | after*)
      info "Certificate has no expiry date"
      return 0
      ;;
  esac

  if ! expiry_epoch=$(date -d "$valid_to" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%S" "$valid_to" +%s 2>/dev/null); then
    warn "Cannot read the expiry date: $valid_to"
    return 1
  fi
  now_epoch=$(date +%s)
  if ((expiry_epoch < now_epoch)); then
    warn "Certificate has EXPIRED"
    return 1
  fi
  info "Certificate valid for ~$(((expiry_epoch - now_epoch) / 3600))h"
}

# ---------- revoke --------------------------------------------------------- #

cmd_revoke() {
  if [[ ! -f "$CERT_FILE" ]]; then
    info "No certificate to revoke"
    return 0
  fi

  # A CA that does not revoke it does not keep the file here, but it is said
  # and it is the exit status: the certificate stays good until it ends.
  local revoked=0
  if [[ -n "$CA_URL" ]]; then
    info "Revoking certificate via step-ca..."
    { [[ "$(cert_signer)" == step ]] && step ssh revoke "$CERT_FILE" --ca-url "$CA_URL"; } || revoked=1
  fi

  # Local removal
  rm -f "$CERT_FILE"
  info "Certificate removed: $CERT_FILE"
  ((revoked == 0)) || error "The CA did not revoke it: it is valid until it expires. Revoke it at $CA_URL"
}

# ---------- main ----------------------------------------------------------- #

subcommand="${1:-}"
shift 2>/dev/null || true

case "$subcommand" in
  issue) cmd_issue "$@" ;;
  status) cmd_status ;;
  revoke) cmd_revoke ;;
  *)
    echo "Usage: dot secret cert new|list|remove"
    echo ""
    echo "Commands:"
    echo "  issue   [--ttl 16h] [--principal user]  Request a short-lived certificate"
    echo "  status                                   Show current certificate status"
    echo "  revoke                                   Revoke and remove certificate"
    echo ""
    echo "Environment:"
    echo "  SSH_CERT_CA_URL          step-ca server URL (enables Smallstep mode)"
    echo "  SSH_CERT_CA_PROVISIONER  step-ca provisioner name"
    echo "  SSH_CERT_TTL             Certificate lifetime (default: 16h)"
    echo "  SSH_CERT_PRINCIPAL       Certificate principal (default: \$USER)"
    ;;
esac
