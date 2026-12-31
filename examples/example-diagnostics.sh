#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Example: Diagnostics and health-check utilities
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

printf 'Doctor script: %s\n' "$repo_root/plugins/doctor/libexec/diagnose.sh"
printf 'Health dashboard: %s\n' "$repo_root/plugins/doctor/libexec/health.sh"
printf 'Smoke test: %s\n' "$repo_root/plugins/doctor/libexec/smoke-test.sh"
printf 'Scorecard: %s\n' "$repo_root/plugins/doctor/libexec/scorecard.sh"
printf 'Snapshot: %s\n' "$repo_root/plugins/doctor/libexec/snapshot.sh"
printf 'Verify state: %s\n' "$repo_root/plugins/doctor/libexec/verify_state.sh"
printf 'Benchmark: %s\n' "$repo_root/plugins/doctor/libexec/benchmark.sh"
printf 'Perf analysis: %s\n' "$repo_root/plugins/doctor/libexec/perf.sh"
printf 'Drift dashboard: %s\n' "$repo_root/plugins/doctor/libexec/drift-dashboard.sh"
printf 'Alias governance: %s\n' "$repo_root/plugins/shell/libexec/alias-governance.sh"
printf 'Aliases cheatsheet: %s\n' "$repo_root/plugins/shell/libexec/aliases-cheatsheet.sh"
printf 'Aliases manifest: %s\n' "$repo_root/plugins/shell/libexec/aliases-manifest.sh"
printf 'Conflicts: %s\n' "$repo_root/plugins/doctor/libexec/conflicts.sh"
printf 'History analysis: %s\n' "$repo_root/plugins/shell/libexec/history-analysis.sh"
printf 'MCP doctor: %s\n' "$repo_root/plugins/mcp/libexec/mcp-doctor.sh"
printf 'Security score: %s\n' "$repo_root/plugins/security/libexec/security-score.sh"
printf 'Secret governance: %s\n' "$repo_root/plugins/secret/libexec/secret-governance.sh"
printf 'Doctor unified: %s\n' "$repo_root/plugins/doctor/libexec/doctor-unified.sh"
printf 'Version locks: %s\n' "$repo_root/plugins/tool/libexec/version-locks.sh"
printf 'Verify: %s\n' "$repo_root/plugins/doctor/libexec/verify.sh"
printf 'A2A conformance: %s\n' "$repo_root/plugins/agent/libexec/a2a-conformance.sh"
printf 'Workstation attestation: %s\n' "$repo_root/plugins/attest/libexec/workstation-attestation.sh"

# Validate all diagnostic scripts have valid syntax
for script in "$repo_root"/plugins/doctor/libexec/*.sh; do
  bash -n "$script" || {
    printf 'FAIL: %s\n' "$script" >&2; exit 1
  }
done
printf 'All %d diagnostic scripts pass syntax check.\n' "$(find "$repo_root/plugins/doctor/libexec" -name "*.sh" | wc -l | tr -d ' ')"
