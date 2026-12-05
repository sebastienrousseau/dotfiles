#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test-kind: structural
# tools/ci/verify-release-tag.sh is tested by running it
# (test_verify_release_tag.sh). This file checks only that both release paths
# call it: release.sh before its first push, and the tag workflow. Driving
# release.sh end to end needs a signing key, a remote and the full preflight.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

release="$REPO_ROOT/scripts/ops/release.sh"
workflow="$REPO_ROOT/.github/workflows/verify-tag-signature.yml"

test_start "release_sh_runs_the_gate_before_pushing"
gate_line="$(grep -n 'verify-release-tag.sh' "$release" | head -1 | cut -d: -f1)"
tag_line="$(grep -n 'git tag -s' "$release" | head -1 | cut -d: -f1)"
push_line="$(grep -n 'git push origin' "$release" | head -1 | cut -d: -f1)"
assert_not_empty "$gate_line" "release.sh calls the gate"
assert_true "[[ ${tag_line:-0} -lt ${gate_line:-0} && ${gate_line:-0} -lt ${push_line:-0} ]]" "after tagging, before the first push"

test_start "tag_workflow_runs_the_gate"
assert_true "grep -q 'tools/ci/verify-release-tag.sh' '$workflow'" "verify-tag-signature.yml calls the gate"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
