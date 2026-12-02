#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail
# Installs this repository's hooks into its own .git/hooks, replacing what is
# there. It takes no argument: --help prints this and writes nothing, and
# anything else fails before a write.

usage() { echo "Usage: scripts/git-hooks/install.sh  (installs pre-commit and pre-push)"; }
case "${1:-}" in
  "") ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
install -m 0755 "${repo_root}/scripts/git-hooks/pre-commit" "${repo_root}/.git/hooks/pre-commit"
install -m 0755 "${repo_root}/scripts/git-hooks/pre-push" "${repo_root}/.git/hooks/pre-push"
echo "Installed pre-commit hook at ${repo_root}/.git/hooks/pre-commit"
echo "Installed pre-push hook at ${repo_root}/.git/hooks/pre-push"

# The prepare-commit-msg this script installed before appended the EUXIS
# branding signature to every commit; the signature was retired on
# 2026-12-02. Remove that copy (and only that one) where it is installed.
old_hook="${repo_root}/.git/hooks/prepare-commit-msg"
if [[ -f "$old_hook" ]] && grep -q 'Appends the EUXIS branding signature' "$old_hook"; then
  rm -f "$old_hook"
  echo "Removed the retired branding prepare-commit-msg hook from ${old_hook}"
fi
