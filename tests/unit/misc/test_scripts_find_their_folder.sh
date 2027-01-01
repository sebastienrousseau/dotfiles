#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# test-kind: structural
# A script finds the files beside it however it was started: by its absolute
# path, by one from another folder, and by its name alone from its own. The
# two lines that find its folder are run as they stand in each script; with an
# absolute path they start no process.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/own-folder.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT

# Named one by one: the mutation run finds a script's tests by its name.
scripts="lib/dot/agent-sandbox.sh
lib/dot/mise-source.sh
lib/dot/utils.sh
plugins/agent/dot-agent
plugins/agent/libexec/agent.sh
plugins/agent/libexec/agents.sh
plugins/agent/libexec/aibom.sh
plugins/agent/libexec/budget.sh
plugins/agent/libexec/skill.sh
plugins/ai/dot-ai
plugins/ai/libexec/ai.sh
plugins/ai/libexec/ai/ai-commands.sh
plugins/ai/libexec/ai/ai-install.sh
plugins/ai/libexec/ai/ai-provision.sh
plugins/ai/libexec/ai/watch-service.sh
plugins/ai/libexec/gateway.sh
plugins/ai/libexec/inventory.sh
plugins/ai/libexec/patterns.sh
plugins/ai/libexec/policy.sh
plugins/attest/dot-attest
plugins/cli/dot-cli
plugins/cli/libexec/completion.sh
plugins/cli/libexec/registry.sh
plugins/cli/templates/go/entry.tmpl
plugins/cli/templates/rust/entry.tmpl
plugins/config/dot-config
plugins/config/libexec/config.sh
plugins/config/libexec/init.sh
plugins/config/libexec/lint.sh
plugins/doctor/dot-doctor
plugins/doctor/libexec/doctor.sh
plugins/doctor/libexec/records.sh
plugins/doctor/libexec/restore.sh
plugins/fleet/dot-fleet
plugins/fleet/libexec/fleet.sh
plugins/fleet/libexec/posture.sh
plugins/mcp/dot-mcp
plugins/mcp/libexec/mcp.sh
plugins/secret/dot-secret
plugins/session/dot-session
plugins/shell/dot-shell
plugins/shell/libexec/shell.sh
plugins/shell/libexec/status.sh
plugins/system/dot-system
plugins/system/libexec/system.sh
plugins/system/libexec/system/host.sh
plugins/system/libexec/system/schedule.sh
plugins/theme/dot-theme
plugins/tool/dot-tool
plugins/tool/libexec/env-emit.sh
plugins/tool/libexec/tool.sh
plugins/tool/libexec/tools/packages.sh
plugins/top/dot-top
plugins/ui/dot-ui
plugins/agent/libexec/a2a-conformance.sh
plugins/shell/libexec/alias-governance.sh
plugins/shell/libexec/aliases-cheatsheet.sh
plugins/shell/libexec/aliases-manifest.sh
plugins/attest/libexec/attest-verify.sh
plugins/doctor/libexec/benchmark.sh
plugins/doctor/libexec/doctor-unified.sh
plugins/doctor/libexec/diagnose.sh
plugins/doctor/libexec/drift-dashboard.sh
plugins/doctor/libexec/health.sh
plugins/shell/libexec/history-analysis.sh
plugins/mcp/libexec/mcp-doctor.sh
plugins/doctor/libexec/perf.sh
plugins/secret/libexec/secret-governance.sh
plugins/security/libexec/security-score.sh
plugins/doctor/libexec/smoke-test.sh
plugins/doctor/libexec/snapshot.sh
plugins/tool/libexec/version-locks.sh
scripts/dot/commands/diagnostics.sh
scripts/dot/commands/manual.sh
scripts/dot/commands/meta.sh
scripts/ops/chaos.sh
scripts/ops/chezmoi-apply.sh
plugins/doctor/libexec/heal-tools.sh
scripts/ops/post-apply-repair.sh
plugins/doctor/libexec/rollback.sh
scripts/ops/setup.sh
plugins/doctor/libexec/backup.sh
scripts/security/check-disclosure-key-expiry.sh
plugins/security/libexec/dns-doh.sh
plugins/security/libexec/encryption-check.sh
plugins/security/libexec/firewall.sh
plugins/security/libexec/lock-screen.sh
plugins/security/libexec/settings-show.sh
plugins/security/libexec/settings.sh
plugins/secret/libexec/ssh-cert.sh
plugins/security/libexec/telemetry-kill.sh
plugins/security/libexec/usb-safety.sh
plugins/theme/libexec/rebuild-themes.sh
plugins/theme/libexec/wallpaper-sync.sh
plugins/system/libexec/tuning/linux.sh
plugins/system/libexec/tuning/show.sh"

# The line, without the name of its variable.
line='^\[\[ "\$[A-Za-z_]+" == /\* \]\] \|\| [A-Za-z_]+="\$\(cd "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)" && pwd\)"$'

test_start "every_script_with_the_line_is_in_the_list"
found="$(cd "$REPO_ROOT" && find bin lib plugins scripts defaults install tools -type f \
  -exec grep -lE "$line" {} + | LC_ALL=C sort)"
assert_equals "$found" "$(LC_ALL=C sort <<<"$scripts")" "and nothing else is"

# lines_of SCRIPT: the assignment and the line after it, then a line that
# prints what they found.
lines_of() {
  awk '/^[A-Za-z_]+="\$\{BASH_SOURCE\[0\]%\/\*\}"$/ {
    name = $0; sub(/=.*/, "", name); print; getline; print; print "printf \"%s\\n\" \"$" name "\""; exit }' "$REPO_ROOT/$1"
}

mkdir -p "$WORK/a/b"
while IFS= read -r script; do
  test_start "${script}_finds_its_folder"
  lines_of "$script" >"$WORK/a/b/s"
  found="$("$BASH" "$WORK/a/b/s" && cd "$WORK/a" && "$BASH" b/s && cd b && "$BASH" s)"
  assert_equals "$WORK/a/b|$WORK/a/b|$WORK/a/b" "$(paste -sd '|' - <<<"$found")" "by a full path, another folder's and its name"
done <<<"$scripts"

print_summary
