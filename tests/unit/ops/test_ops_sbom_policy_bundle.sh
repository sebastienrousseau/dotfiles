#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

BUNDLE_SCRIPT="$REPO_ROOT/tools/release/package-policy-bundles.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox
WORKFLOW_FILE="$REPO_ROOT/.github/workflows/policy-bundle-release.yml"

test_start "sbom_bundle_script_exists"
assert_file_exists "$BUNDLE_SCRIPT" "package-policy-bundles.sh should exist"

test_start "sbom_workflow_has_syft_step"
assert_file_contains "$WORKFLOW_FILE" "uses: ./.github/actions/setup-anchore" "workflow should install syft"

test_start "sbom_workflow_has_verification_step"
assert_file_contains "$WORKFLOW_FILE" "Verify SBOM presence" "workflow should verify SBOM"

# Build a bundle into a temp dir and check what it contains.
BUNDLE_OUT="$(mktemp -d -t dot-policy-bundle.XXXXXX)"
bundle_json="$(bash "$BUNDLE_SCRIPT" --output-dir "$BUNDLE_OUT" --json 2>/dev/null)"
bundle_field() { python3 -c 'import json,sys; print(json.loads(sys.argv[1])[sys.argv[2]])' "$bundle_json" "$1" 2>/dev/null; }
archive="$(bundle_field archive)"

test_start "sbom_bundle_json_names_its_artifacts"
assert_file_exists "$archive" "the archive the JSON names exists"
assert_file_exists "$(bundle_field checksum)" "so does its checksum file"
assert_file_exists "$(bundle_field sbom)" "and the SBOM"

test_start "sbom_bundle_checksum_matches_the_archive"
expected_sum="$(awk '{print $1}' "$(bundle_field checksum)")"
actual_sum="$( (sha256sum "$archive" 2>/dev/null || shasum -a 256 "$archive") | awk '{print $1}')"
assert_equals "$expected_sum" "$actual_sum" "the published checksum is the archive's"

test_start "sbom_bundle_carries_the_sbom_and_both_cards"
listing="$(tar -tzf "$archive")"
assert_contains "/sbom.cyclonedx.json" "$listing" "the CycloneDX SBOM"
assert_contains "/.well-known/agent-card.json" "$listing" "the A2A agent card"
assert_contains "/.well-known/mcp/server-card.json" "$listing" "the MCP server card"
assert_equals "CycloneDX" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("bomFormat"))' "$(bundle_field sbom)" 2>&1)" \
  "the SBOM is CycloneDX"
rm -rf "$BUNDLE_OUT"

test_start "bundle_version_and_text_report"
BUNDLE_OUT="$(mktemp -d -t dot-policy-bundle.XXXXXX)"
rc=0
out="$(PATH="$(path_without "$BUNDLE_OUT/no-syft" syft)" bash "$BUNDLE_SCRIPT" -o "$BUNDLE_OUT/out" --version 2031.07 2>&1)" || rc=$?
assert_equals "0" "$rc" "without syft it succeeds"
assert_equals "Policy bundle archive: $BUNDLE_OUT/out/policy-bundles-2031.07.tar.gz
Policy bundle checksum: $BUNDLE_OUT/out/policy-bundles-2031.07.sha256" "$out" "and says what it wrote, under that version"
assert_equals "1.5|dotfiles-policy-bundles|2031.07" \
  "$(jq -r '"\(.specVersion)|\(.metadata.component.name)|\(.metadata.component.version)"' "$BUNDLE_OUT/out/policy-bundles-2031.07/sbom.cyclonedx.json")" \
  "with an SBOM of its own that names the bundle"

test_start "bundle_checksum_verifies_after_a_download"
sums() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }
mkdir -p "$BUNDLE_OUT/download"
cp "$BUNDLE_OUT/out/policy-bundles-2031.07.tar.gz" "$BUNDLE_OUT/out/policy-bundles-2031.07.sha256" "$BUNDLE_OUT/download/"
rm -rf "$BUNDLE_OUT/out"
rc=0
out="$(cd "$BUNDLE_OUT/download" && sums -c policy-bundles-2031.07.sha256 2>&1)" || rc=$?
assert_equals "0|policy-bundles-2031.07.tar.gz: OK" "$rc|$out" "next to the archive, whatever directory built it"

test_start "bundle_without_sha256sum"
printf '#!/bin/sh\necho "sum-from-$1-$2  $3"\n' >"$BUNDLE_OUT/no-syft/shasum.new"
mv -f "$BUNDLE_OUT/no-syft/shasum.new" "$BUNDLE_OUT/no-syft/shasum"
chmod +x "$BUNDLE_OUT/no-syft/shasum"
rm -f "$BUNDLE_OUT/no-syft/sha256sum"
rc=0
PATH="$BUNDLE_OUT/no-syft" bash "$BUNDLE_SCRIPT" -o "$BUNDLE_OUT/mac" -v 1 >/dev/null 2>&1 || rc=$?
assert_equals "0|sum-from--a-256  policy-bundles-1.tar.gz" "$rc|$(cat "$BUNDLE_OUT/mac/policy-bundles-1.sha256" 2>/dev/null)" "macOS uses shasum"

test_start "the_attested_bundle_is_the_uploaded_one"
attest="$(sed -n '/^  attest-policy-bundle:/,/^  policy-bundle-summary:/p' "$WORKFLOW_FILE")"
assert_contains "uses: actions/download-artifact@" "$attest" "the attest job takes the artifact"
assert_not_contains "package-policy-bundles.sh" "$attest" "and builds no other"

test_start "bundle_needs_every_artifact"
mkdir -p "$BUNDLE_OUT/tree/dot_config/dotfiles"
cp "$REPO_ROOT/defaults/dot_config/dotfiles/policy-bundles.json" "$BUNDLE_OUT/tree/dot_config/dotfiles/"
rc=0
out="$(REPO_ROOT="$BUNDLE_OUT/tree" bash "$BUNDLE_SCRIPT" --output-dir "$BUNDLE_OUT/bad" 2>&1)" || rc=$?
assert_equals "1|Missing required policy bundle artifact: dot_config/dotfiles/model-registry.json" "$rc|$out" "a missing one is named"
assert_equals "" "$(find "$BUNDLE_OUT/bad" -name '*.tar.gz')" "and there is no archive"

test_start "bundle_needs_jq"
rm -f "$BUNDLE_OUT/no-syft/jq"
rc=0
out="$(PATH="$BUNDLE_OUT/no-syft" OUTPUT_DIR="$BUNDLE_OUT/none" bash "$BUNDLE_SCRIPT" 2>&1)" || rc=$?
assert_equals "1|jq is required for policy bundle packaging." "$rc|$out" "without it nothing is built"
rm -rf "$BUNDLE_OUT"

test_start "sbom_bundle_help_and_unknown_options_build_nothing"
help_out="$(mktemp -d -t dot-policy-help.XXXXXX)"
OUTPUT_DIR="$help_out/out" bash "$BUNDLE_SCRIPT" --help >/dev/null 2>&1
assert_equals "0" "$?" "--help exits 0"
OUTPUT_DIR="$help_out/out" bash "$BUNDLE_SCRIPT" --bogus >/dev/null 2>&1
assert_equals "2" "$?" "an unknown option exits 2"
assert_equals "false" "$([[ -e "$help_out/out" ]] && echo true || echo false)" "neither builds a bundle"
rm -rf "$help_out"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
