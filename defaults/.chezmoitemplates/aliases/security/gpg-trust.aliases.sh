# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# GPG Fingerprints, Trust & Cleanup

alias gpgfp='gpg --fingerprint'
alias gpgcheck='gpg --check-signatures'
alias gpgsig='gpg --list-signatures'

gpgtrust() {
  [[ -z "$1" ]] && {
    echo "Usage: gpgtrust <key_id>"
    return 1
  }
  gpg --edit-key "$1" trust quit
}

gpgclean() {
  # Deletes expired keys from keyring using machine-readable output: the
  # second field is a key's validity, e for an expired one. (The twelfth, once
  # read here, is what a key can do: there, e means that it can encrypt.)
  local expired_keys=() type validity keyid
  while IFS=: read -r type validity _ _ keyid _; do
    if [[ "$type" == "pub" && "$validity" == e ]]; then
      expired_keys+=("$keyid")
    fi
  done < <(gpg --list-keys --with-colons 2>/dev/null)

  if [[ ${#expired_keys[@]} -eq 0 ]]; then
    echo "No expired keys found."
    return 0
  fi

  echo "Found ${#expired_keys[@]} expired key(s). Deleting..."
  for keyid in "${expired_keys[@]}"; do
    gpg --batch --yes --delete-keys "$keyid" && echo "Deleted key: $keyid"
  done
}
