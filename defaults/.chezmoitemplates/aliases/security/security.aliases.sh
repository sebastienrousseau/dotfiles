# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Security Aliases - Main loader
# Loads all security tool submodules based on available commands

[[ -n "${_SECURITY_ALIASES_LOADED:-}" ]] && return 0
_SECURITY_ALIASES_LOADED=1

# `strict` enables high-impact aliases (firewall mutation, etc.).
_DOTFILES_SECURITY_MODE="${DOTFILES_SECURITY_MODE:-standard}"

# Get the directory containing this script
_SECURITY_ALIASES_DIR="${BASH_SOURCE[0]%/*}"

# _security_load <module>...: source each submodule that is installed here.
_security_load() {
  local module
  for module in "$@"; do
    if [[ -f "${_SECURITY_ALIASES_DIR}/${module}.aliases.sh" ]]; then
      # shellcheck source=/dev/null
      source "${_SECURITY_ALIASES_DIR}/${module}.aliases.sh"
    fi
  done
}

# OpenSSL aliases
if command -v openssl >/dev/null 2>&1; then
  # Basic Aliases
  alias ssl='openssl'          # OpenSSL shortcut
  alias sslv='openssl version' # Show OpenSSL version
  alias sslhelp='openssl help' # Show OpenSSL help

  # Load OpenSSL submodules
  _security_load \
    openssl-certs \
    openssl-csr \
    openssl-keys \
    openssl-conversion \
    openssl-connections \
    openssl-verification \
    openssl-crypto \
    openssl-server
fi

# GPG aliases
if command -v gpg >/dev/null 2>&1; then
  _security_load \
    gpg-keys \
    gpg-crypto \
    gpg-keyserver \
    gpg-trust
fi

# SSH aliases
if command -v ssh >/dev/null 2>&1; then
  _security_load \
    ssh-keys \
    ssh-config \
    ssh-tunnels
fi

# UFW aliases (Linux-only)
if [[ "${OSTYPE:-}" == linux* ]] && command -v ufw >/dev/null 2>&1 && [[ "${_DOTFILES_SECURITY_MODE}" == "strict" ]]; then
  _security_load ufw-rules
fi

# Crypto utilities (checksums, password generation)
_security_load crypto-utils

# Nmap scanning
if command -v nmap >/dev/null 2>&1; then
  _security_load nmap-scanning
fi

# Security audit tools (lynis, fail2ban)
_security_load security-audit

unset _SECURITY_ALIASES_DIR _DOTFILES_SECURITY_MODE
unset -f _security_load
