#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck shell=bash
# What the scripts here that write a file encrypted with age share
# (proofs/Dotfiles/Seal.lean and Whole.lean).
# Sourced by create-secrets-file.sh; inherits set -euo pipefail
# So does encrypt-ssh-key.sh.

_SEAL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/whole-file.sh
source "${DOT_SDK:-$_SEAL_DIR/../../../lib/dot}/whole-file.sh"

KEYRING_DIR="$HOME/.config/chezmoi"
AGE_KEY="$KEYRING_DIR/key.txt"

# seal_need_age: stop unless there is a key, and age to use it.
seal_need_age() {
  if [ ! -f "$AGE_KEY" ]; then
    echo "Age identity not found: $AGE_KEY"
    echo "Run: dot secret init"
    exit 1
  fi
  if ! command -v age >/dev/null || ! command -v age-keygen >/dev/null; then
    echo "age not found. Install it first."
    exit 1
  fi
}

# seal: stdin, encrypted for the owner's own key, on stdout.
seal() {
  local recipient
  recipient="$(age-keygen -y "$AGE_KEY")" || return 1
  age -R <(printf '%s' "$recipient")
}

# seal_new FILE: write stdin to FILE, encrypted. 0 written, 2 it is there
# already and stays; any other status is a failure, which it reports.
seal_new() {
  local rc=0
  dot_write_whole "$1" seal || rc=$?
  case "$rc" in
    0 | 2) ;;
    *) echo "Not encrypted: age failed, and $1 was not written" ;;
  esac
  return "$rc"
}

# seal_key_file KEY: where the encrypted copy of the SSH key KEY goes. Each
# name has its own, or a second key would be taken for one already encrypted.
seal_key_file() {
  printf '%s\n' "$KEYRING_DIR/encrypted_$(basename "$1").age"
}
