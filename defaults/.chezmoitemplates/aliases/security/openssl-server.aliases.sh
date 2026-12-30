# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# OpenSSL Server & CA Operations

# CA Operations
sslca() {
  # Typically requires a CA config file. Adjust as needed.
  openssl ca "$@"
}

# Speed Testing
alias sslspeed='openssl speed'

# Server Testing and Setup: for this computer only, unless an address says
# otherwise (0.0.0.0:4433 is every address).
sslserver() {
  if [[ -z "$1" || -z "$2" ]]; then
    echo "Usage: sslserver <cert_file> <key_file> [port | address:port]"
    echo "Default: 127.0.0.1:4433, which only this computer reaches"
    return 1
  fi
  local accept="${3:-4433}"
  [[ "$accept" == *:* ]] || accept="127.0.0.1:$accept"
  # LibreSSL, which macOS has, takes no address and listens on all of them.
  if openssl version | grep -q LibreSSL; then accept="0.0.0.0:${accept##*:}"; fi
  case "$accept" in
    127.0.0.1:* | localhost:* | "[::1]:"*) ;;
    *) echo "sslserver: everybody on this network can connect to port ${accept##*:}. Press Ctrl-C to stop." ;;
  esac
  if [[ "$accept" == 0.0.0.0:* ]]; then accept="${accept##*:}"; fi
  openssl s_server -cert "$1" -key "$2" -accept "$accept"
}
