#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Usage: dot secret new [FILE]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=seal.sh
source "$SCRIPT_DIR/seal.sh"

OUT_FILE="${1:-$KEYRING_DIR/encrypted_secrets.env.age}"

seal_need_age

rc=0
printf '%s\n' "# Add secrets as KEY=VALUE" "EXAMPLE_TOKEN=change_me" | seal_new "$OUT_FILE" || rc=$?
if [ "$rc" = 2 ]; then
  echo "Secrets file already exists: $OUT_FILE"
  exit 0
fi
[ "$rc" = 0 ] || exit 1

cat <<MSG
Created encrypted secrets file:
  $OUT_FILE

Edit it with:
  dot secret edit
MSG
