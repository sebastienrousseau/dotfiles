#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
set -euo pipefail
# Installs this repository's hooks into its own .git/hooks, replacing what is
# there. It takes no argument: --help prints this and writes nothing, and
# anything else fails before a write.

usage() { echo "Usage: scripts/git-hooks/install.sh  (installs pre-commit, pre-push, prepare-commit-msg)"; }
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
install -m 0755 "${repo_root}/scripts/git-hooks/prepare-commit-msg" "${repo_root}/.git/hooks/prepare-commit-msg"
echo "Installed pre-commit hook at ${repo_root}/.git/hooks/pre-commit"
echo "Installed pre-push hook at ${repo_root}/.git/hooks/pre-push"
echo "Installed prepare-commit-msg hook at ${repo_root}/.git/hooks/prepare-commit-msg"
