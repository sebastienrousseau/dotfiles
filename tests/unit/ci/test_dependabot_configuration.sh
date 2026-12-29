#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The folders Dependabot looks in for Docker images each have one, and it
# leaves the Ubuntu release alone.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

DEPENDABOT="$REPO_ROOT/.github/dependabot.yml"
# docker EXPRESSION: over `u`, its docker entries.
docker() { config_query "$DEPENDABOT" "[(${1}) for u in d['updates'] if u['package-ecosystem'] == 'docker']"; }

test_start "dependabot_docker_covers_every_folder_with_an_image"
images="$(find "$REPO_ROOT" \( -name .git -o -name node_modules -o -name target \) -prune -o -type f -name 'Dockerfile*' ! -name '*.dockerignore' -print)"
folders="$(while IFS= read -r image; do dirname "${image#"$REPO_ROOT"}"; done <<<"$images" | LC_ALL=C sort -u)"
assert_equals "$folders" "$(docker "sorted(u.get('directories') or [u.get('directory')])")" \
  "and no other: it does not look below a folder, and fails on one with no image"

test_start "dependabot_preserves_ubuntu_platform_contracts"
assert_equals "version-update:semver-major
version-update:semver-minor" "$(docker "[sorted(i['update-types']) for i in u['ignore'] if i['dependency-name'] == 'ubuntu']")" \
  "a new Ubuntu release is our decision"

test_start "sandbox_keeps_ubuntu_lts_contract"
assert_file_contains "$REPO_ROOT/tests/Dockerfile.sandbox" "FROM ubuntu:24.04@sha256:" \
  "the sandbox remains on its declared Ubuntu 24.04 LTS release"

print_summary
