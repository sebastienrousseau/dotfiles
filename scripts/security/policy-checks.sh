#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by policy-show.sh, which prints the security policy, and by
# enforce-policies.sh, which checks it; inherits set -euo pipefail.
#
# A short list of patterns that are unambiguous on sight, scanned over
# TRACKED files only.
#
# The previous list could not pass on any real repository. `[0-9a-f]{32,}`
# matches every git SHA, checksum and fingerprint in the tree, so it fired
# unconditionally; and `key\s*=\s*"..."` matches documentation, test
# fixtures and any config key whose name ends in "key". Four of the six
# patterns reported a violation on a clean checkout, which trains a reader
# to ignore the output — the opposite of what a gate is for.
#
# What survives is the shapes that do not occur by accident. Everything
# else is gitleaks' job, and it does it with entropy analysis and an
# allowlist rather than a bare grep.
# shellcheck disable=SC2034 # read by enforce-policies.sh
SECRET_PATTERNS=(
  'AKIA[0-9A-Z]{16}'                   # AWS access key id
  'ASIA[0-9A-Z]{16}'                   # AWS temporary access key id
  '-----BEGIN [A-Z ]*PRIVATE KEY-----' # any PEM private key block
  'xox[baprs]-[0-9A-Za-z-]{10,}'       # Slack token
  'ghp_[0-9A-Za-z]{36}'                # GitHub personal access token
  'AIza[0-9A-Za-z_-]{35}'              # Google API key
)

# security_policy_checks: one line a check, `function|tool|name|rule`. The
# check is skipped where its tool is missing; without a tool it always runs.
security_policy_checks() {
  cat <<'EOF'
scan_secrets||Secrets scanning|No credential in a tracked file or in the history
check_file_permissions||File permissions validation|No tracked file that everybody can write, no text file that can run
validate_shell_scripts|shellcheck|Shell script analysis (shellcheck)|No shellcheck error in a tracked script
validate_policies|opa|OPA policy validation|The rules in .github/security-policies pass their own tests
check_sensitive_files||Sensitive files detection|No key, certificate, .env or credentials file is tracked
EOF
}
