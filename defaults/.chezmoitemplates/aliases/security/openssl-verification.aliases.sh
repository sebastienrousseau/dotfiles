# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# OpenSSL Certificate Verification

sslverify() {
  [[ -z "$1" ]] && {
    echo "Usage: sslverify <certificate_file> [more_files]"
    return 1
  }
  openssl verify "$@"
}

sslverifycapath() {
  [[ -z "$1" ]] && {
    echo "Usage: sslverifycapath <certificate_file> [more_files]"
    return 1
  }
  openssl verify -CApath /etc/ssl/certs/ "$@"
}

sslcrl() {
  [[ -z "$1" ]] && {
    echo "Usage: sslcrl <crl_file>"
    return 1
  }
  openssl crl -in "$1" -text -noout
}
