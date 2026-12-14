#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Regression test ensuring every Dockerfile FROM base image is @sha256:-pinned (P1.21 / F35).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "all_dockerfile_from_lines_are_digest_pinned"
unpinned=""
while IFS= read -r df; do
  [[ -z "$df" ]] && continue
  while IFS= read -r line; do
    # Skip multi-stage references (`FROM builder AS ...`) without a registry/tag.
    img="$(awk '{print $2}' <<<"$line")"
    [[ "$img" == "scratch" ]] && continue
    [[ "$img" != *:* && "$img" != */* ]] && continue
    if [[ "$img" != *@sha256:* ]]; then
      unpinned+="$df: $line"$'\n'
    fi
  done < <(grep -E '^FROM[[:space:]]+' "$REPO_ROOT/$df" || true)
done < <(git -C "$REPO_ROOT" ls-files '*Dockerfile*')

assert_equals "" "$unpinned" "every Dockerfile FROM image is pinned by @sha256 digest"

test_summary
