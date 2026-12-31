#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Script: teleport.sh
# Description: Deploys dotfiles to a remote host ephemerally.
# Usage: ./teleport.sh user@hostname

set -euo pipefail

TARGET="${1:-}"

if [[ -z "$TARGET" ]]; then
  echo "Usage: dot fleet push user@host" >&2
  exit 64 # usage error (ADR-020 N10)
fi
# A push to one host has no options: `--dry-run` here must not push.
if [[ $# -gt 1 ]]; then
  echo "dot fleet push: '$2' is not taken with a host named; nothing was sent" >&2
  exit 64
fi

# Validate SSH target: must be user@host format, no shell metacharacters
if [[ ! "$TARGET" =~ ^[a-zA-Z0-9_][a-zA-Z0-9._-]*@[a-zA-Z0-9][a-zA-Z0-9._-]*$ ]]; then
  echo "Invalid SSH target: $TARGET" >&2
  echo "Expected format: user@hostname (alphanumeric, dots, hyphens, underscores only)" >&2
  exit 1
fi

echo " Teleporting dotfiles to ${TARGET}..."

# 1. Archive the current state
# 2. Pipe to SSH
# 3. Extract in remote home directory with safety flags
#    --no-same-owner: don't try to preserve owner (non-root)
#    --strip-components=0: don't strip path components
chezmoi archive | ssh "$TARGET" 'tar xz -C "$HOME" --no-same-owner'

echo " Teleport successful!"
echo "   Note: Changes are applied to files, but shell may need restart or sourcing."
