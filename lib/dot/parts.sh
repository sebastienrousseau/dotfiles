#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by the check, verify and status commands; inherits set -euo pipefail.
#
# What a report of several parts adds up to. Modelled in
# proofs/Dotfiles/Parts.lean. Bash 3.2 compatible.

## dot_parts_ok PART... — true when each part of a check is good: ok, or warn (worth knowing, no fault). A part that failed, one that gave no answer (unknown), any other word, and no part at all are not.
dot_parts_ok() {
  local part
  [[ $# -gt 0 ]] || return 1
  for part in "$@"; do
    [[ "$part" == ok || "$part" == warn ]] || return 1
  done
}
