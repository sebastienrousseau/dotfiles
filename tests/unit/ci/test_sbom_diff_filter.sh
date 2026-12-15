#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Behavioural regression test for the SPDX SBOM diff filter in
# .github/workflows/sbom-diff.yml (excludes synthetic SPDXRef-DocumentRoot-*
# directory containers such as base@unknown vs pr@unknown and deduplicates
# repeated action usages).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sbom-diff.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

WORKFLOW="$REPO_ROOT/.github/workflows/sbom-diff.yml"
FILTER="$(sed -n "s/^[[:space:]]*filter='\(.*\)'$/\1/p" "$WORKFLOW")"

test_start "sbom_diff_workflow_declares_document_root_filter"
assert_not_equals "" "$FILTER" "extracts jq filter from sbom-diff.yml"

test_start "identical_trees_under_base_and_pr_produce_zero_diff"
cat >"$WORK/base.spdx.json" <<'JSON'
{
  "packages": [
    {"SPDXID": "SPDXRef-DocumentRoot-Directory-base", "name": "base"},
    {"SPDXID": "SPDXRef-Package-checkout-1", "name": "actions/checkout", "versionInfo": "3d3c42e5"},
    {"SPDXID": "SPDXRef-Package-harden-1", "name": "step-security/harden-runner", "versionInfo": "a0aec960"}
  ]
}
JSON
cat >"$WORK/pr.spdx.json" <<'JSON'
{
  "packages": [
    {"SPDXID": "SPDXRef-DocumentRoot-Directory-pr", "name": "pr"},
    {"SPDXID": "SPDXRef-Package-checkout-1", "name": "actions/checkout", "versionInfo": "3d3c42e5"},
    {"SPDXID": "SPDXRef-Package-checkout-2", "name": "actions/checkout", "versionInfo": "3d3c42e5"},
    {"SPDXID": "SPDXRef-Package-harden-1", "name": "step-security/harden-runner", "versionInfo": "a0aec960"}
  ]
}
JSON

jq -r "$FILTER" "$WORK/base.spdx.json" | sort -u >"$WORK/base.txt"
jq -r "$FILTER" "$WORK/pr.spdx.json" | sort -u >"$WORK/pr.txt"
comm -13 "$WORK/base.txt" "$WORK/pr.txt" >"$WORK/added.txt"
comm -23 "$WORK/base.txt" "$WORK/pr.txt" >"$WORK/removed.txt"

assert_equals "0" "$(wc -l <"$WORK/added.txt" | tr -d ' ')" "no false-positive pr@unknown or duplicate action addition"
assert_equals "0" "$(wc -l <"$WORK/removed.txt" | tr -d ' ')" "no false-positive base@unknown removal"

test_start "real_version_bump_is_reported_once"
cat >"$WORK/pr-bump.spdx.json" <<'JSON'
{
  "packages": [
    {"SPDXID": "SPDXRef-DocumentRoot-Directory-pr", "name": "pr"},
    {"SPDXID": "SPDXRef-Package-checkout-1", "name": "actions/checkout", "versionInfo": "3d3c42e5"},
    {"SPDXID": "SPDXRef-Package-harden-1", "name": "step-security/harden-runner", "versionInfo": "ffffffff"}
  ]
}
JSON

jq -r "$FILTER" "$WORK/pr-bump.spdx.json" | sort -u >"$WORK/pr-bump.txt"
assert_equals "step-security/harden-runner@ffffffff" "$(comm -13 "$WORK/base.txt" "$WORK/pr-bump.txt")" "reports new version"
assert_equals "step-security/harden-runner@a0aec960" "$(comm -23 "$WORK/base.txt" "$WORK/pr-bump.txt")" "reports old version"

print_summary
