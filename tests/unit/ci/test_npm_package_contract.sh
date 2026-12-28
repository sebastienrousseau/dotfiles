#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The npm package holds the installer and its licences, nothing else.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

test_start "npm_package_lists_the_installer_and_both_licences"
assert_equals "CHANGELOG.md
LICENSE-APACHE
LICENSE-MIT
README.md
install.sh
package.json
tools/README.md
tools/ci/install-chezmoi-verified.sh" "$(config_query "$REPO_ROOT/package.json" 'sorted(d["files"])')" \
  "so neither scripts nor the files it applies"

test_start "npm_pack_matches_allowlist"
if command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1; then
  assert_exit_code 0 "cd '$REPO_ROOT' && node scripts/qa/verify-npm-package.mjs"
else
  assert_true "true" "skipped (node/npm unavailable)"
fi

print_summary
