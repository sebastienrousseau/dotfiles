#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: dot secret key new [KEY [FILE]]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=seal.sh
source "$SCRIPT_DIR/seal.sh"

KEY_PATH="${1:-$HOME/.ssh/id_ed25519}"
OUT_FILE="${2:-$(seal_key_file "$KEY_PATH")}"

if [ ! -f "$KEY_PATH" ]; then
  echo "SSH key not found: $KEY_PATH"
  exit 1
fi

seal_need_age

rc=0
seal_new "$OUT_FILE" <"$KEY_PATH" || rc=$?
if [ "$rc" = 2 ]; then
  echo "Encrypted file already exists: $OUT_FILE"
  echo "If it holds another key, name another file: dot secret key new $KEY_PATH FILE"
  exit 0
fi
[ "$rc" = 0 ] || exit 1

cat <<MSG
Encrypted SSH key written to:
  $OUT_FILE

This file is local only. If you want to track it in dotfiles, run:
  chezmoi add --encrypt $OUT_FILE
MSG
