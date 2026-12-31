#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Example: Security operations and hardening scripts
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

printf 'Firewall: %s\n' "$repo_root/plugins/security/libexec/firewall.sh"
printf 'DNS DoH: %s\n' "$repo_root/plugins/security/libexec/dns-doh.sh"
printf 'Encryption check: %s\n' "$repo_root/plugins/security/libexec/encryption-check.sh"
printf 'Enforce policies: %s\n' "$repo_root/plugins/security/libexec/enforce-policies.sh"
printf 'Lock configs: %s\n' "$repo_root/plugins/security/libexec/lock-configs.sh"
printf 'Lock screen: %s\n' "$repo_root/plugins/security/libexec/lock-screen.sh"
printf 'Manage secrets: %s\n' "$repo_root/plugins/security/libexec/manage-secrets.sh"
printf 'SSH certificates: %s\n' "$repo_root/plugins/secret/libexec/ssh-cert.sh"
printf 'Telemetry kill: %s\n' "$repo_root/plugins/security/libexec/telemetry-kill.sh"
printf 'USB safety: %s\n' "$repo_root/plugins/security/libexec/usb-safety.sh"
printf 'Backup: %s\n' "$repo_root/plugins/doctor/libexec/backup.sh"

# Validate all security scripts have valid syntax
for script in "$repo_root"/plugins/security/libexec/*.sh; do
  bash -n "$script" || {
    printf 'FAIL: %s\n' "$script" >&2; exit 1
  }
done
printf 'All %d security scripts pass syntax check.\n' "$(find "$repo_root/plugins/security/libexec" -name "*.sh" | wc -l | tr -d ' ')"
