#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Policy tests for PRIVACY.md and SECURITY.md required clauses (P1.42, P1.44, F44, F59).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "privacy_md_exists_and_documents_zero_telemetry_and_retention"
assert_file_exists "$REPO_ROOT/PRIVACY.md" "root PRIVACY.md exists"
assert_file_contains "$REPO_ROOT/PRIVACY.md" "zero telemetry" "states zero telemetry"
assert_file_contains "$REPO_ROOT/PRIVACY.md" "makes no recordings" "says sessions are not recorded"
assert_file_contains "$REPO_ROOT/PRIVACY.md" "30 days" "documents 30-day log retention"
assert_file_contains "$REPO_ROOT/PRIVACY.md" "90 days" "documents 90-day cost/audit retention"

test_start "security_md_documents_sla_ai_triage_cra_and_scorecard_ceiling"
assert_file_exists "$REPO_ROOT/SECURITY.md" "root SECURITY.md exists"
assert_file_contains "$REPO_ROOT/SECURITY.md" "security/advisories" "links private disclosure channel"
assert_file_contains "$REPO_ROOT/SECURITY.md" "AI-generated vulnerability reports" "documents AI report triage budget"
assert_file_contains "$REPO_ROOT/SECURITY.md" "Cyber Resilience Act" "documents non-commercial CRA position"
assert_file_contains "$REPO_ROOT/SECURITY.md" "OpenSSF Scorecard ceiling" "documents one-maintainer Scorecard ceiling"

test_summary
