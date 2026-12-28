#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The npx smoke test needs Docker and the network, so it is not among the
# integration tests: core-contracts.yml runs it by itself.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

test_start "consumer_smoke_is_not_a_native_integration_test"
assert_file_not_exists "$REPO_ROOT/tests/integration/test_npx_clean_container.sh"

test_start "consumer_smoke_keeps_its_explicit_ci_gate"
command="$(config_query "$REPO_ROOT/.github/workflows/core-contracts.yml" \
  '[s["run"] for s in steps() if "test_npx_clean_container.sh" in s.get("run", "")]')"
read -r shell script version rest <<<"$command"
assert_equals "bash|yes|" "$shell|$([[ -f "$REPO_ROOT/$script" ]] && echo yes)|$rest" "one step runs the file: $command"
assert_equals "$version" "$(grep -oE '^[0-9]+\.[0-9]+\.[0-9]+$' <<<"$version")" "with a released version"

print_summary
