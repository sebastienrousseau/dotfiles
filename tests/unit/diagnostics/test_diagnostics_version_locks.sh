#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

TEST_SCRIPT="$REPO_ROOT/plugins/tool/libexec/version-locks.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

# The report reads the managed conf.d. An inline-table entry (first-party
# tools carry minimum_release_age = "0s") shows its version, not the table
# syntax, and the update note points at conf.d: config.toml pins shadow it.
test_start "version_locks_reports_conf_d_versions_and_where_to_edit"
FX="$(mktemp -d)"
mkdir -p "$FX/defaults/dot_config/mise/conf.d"
echo defaults >"$FX/.chezmoiroot"
cat >"$FX/defaults/dot_config/mise/conf.d/00-dotfiles.toml" <<'TOML'
[tools]
node = "26"
"github:me/tool" = { version = "0.0.54", minimum_release_age = "0s" }
TOML
out="$(CHEZMOI_SOURCE_DIR="$FX" NO_COLOR=1 bash "$TEST_SCRIPT" 2>&1 | sed 's/[[:space:]]\{1,\}/ /g')"
assert_contains "github:me/tool 0.0.54" "$out" "an inline table's version is reported" || true
assert_contains "node 26" "$out" "a plain version is reported" || true
assert_contains "Edit defaults/dot_config/mise/conf.d/00-dotfiles.toml" "$out" "the note names conf.d as the place to edit" || true

test_start "version_locks_with_a_chezmoiroot_that_names_nothing"
mv "$FX/defaults/dot_config" "$FX/dot_config"
echo gone >"$FX/.chezmoiroot"
out="$(CHEZMOI_SOURCE_DIR="$FX" NO_COLOR=1 bash "$TEST_SCRIPT" 2>&1 | sed 's/[[:space:]]\{1,\}/ /g')"
rm -rf "${FX:?}"
assert_contains "node 26" "$out" "the repository itself is read" || true

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
