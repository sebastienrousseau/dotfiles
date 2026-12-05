#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# =============================================================================
# verify-release-tag.sh [--delete-on-failure] <tag> [repo_dir] [signers_file]
#
# Passes when <tag> has a good signature from a release signer and repo_dir's
# HEAD (default: the current directory) is the tagged commit: the check
# install.sh runs on every first install (verify_release_tag), against the
# signers it embeds. signers_file (allowed_signers format) replaces them, for
# tests only. --delete-on-failure deletes the local tag when the check fails.
#
# v0.2.558 was signed with a key install.sh did not trust and published, so
# every install of it failed. scripts/ops/release.sh runs this before pushing
# a tag, and verify-tag-signature.yml on every pushed tag.
# =============================================================================

set -euo pipefail

usage() {
  echo "usage: verify-release-tag.sh [--delete-on-failure] <tag> [repo_dir] [signers_file]" >&2
  exit 2
}

delete=0
if [[ "${1:-}" == "--delete-on-failure" ]]; then
  delete=1
  shift
fi
[[ -n "${1:-}" ]] || usage
tag="$1"
dir="${2:-.}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# shellcheck source=install.sh disable=SC1091
source "$root/install.sh"
signers="$DOTFILES_ALLOWED_SIGNERS"
if [[ -n "${3:-}" ]]; then
  signers="$(cat "$3")"
fi

if verify_release_tag "$dir" "$tag" "$signers"; then
  echo "${tag}: signed by a release signer embedded in install.sh"
  exit 0
fi
echo "${tag}: not signed by a release signer embedded in install.sh, or HEAD is not its commit; every install of it would fail" >&2
if [[ $delete -eq 1 ]]; then
  git -C "$dir" tag -d "$tag" >/dev/null
  echo "${tag}: deleted; sign with a key listed in KEYS.asc and install.sh" >&2
fi
exit 1
