#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# A script finds the rest of dot beside itself. Started by its bare name from
# its own folder, it is told no folder at all and has to ask for it; were it to
# take the name for the folder, each `source` after that would fail. Every
# script below is read up to its first use of that folder and stopped there, so
# none of them does anything.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-folders.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache"

SCRIPTS="
lib/dot/agent-sandbox.sh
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
plugins/system/libexec/tuning/show.sh
"

# folder_of FILE: the folder FILE takes for its own when it is started by its
# bare name. FILE ends at the first command after it has looked.
folder_of() {
  (cd "$REPO_ROOT/${1%/*}" && "$BASH" -c '
    before() {
      ((BASH_SUBSHELL == 0)) || return 0
      ((++seen < 25)) || { echo "did not look for its folder" && exit 1; }
      case "$1" in
        *"=\"\${BASH_SOURCE[0]%/*}\"" | *"=\${BASH_SOURCE[0]%/*}") own="${1%%=*}" ;;
        "[["* | *BASH_SOURCE*) ;;
        *) [[ -z "$own" ]] || { echo "${!own}" && exit 0; } ;;
      esac
    }
    shopt -u sourcepath
    own="" seen=0 script="$1"
    shift
    set -T
    trap '\''before "$BASH_COMMAND"'\'' DEBUG
    source "$script"' _ "${1##*/}" 2>&1 </dev/null) |
    grep -v ': BASH_SOURCE\[0\]: unbound variable$' # bash 3.2 has none inside the trap
}

# A script that no longer looks must be stopped as well, before it acts.
test_start "a_script_that_does_not_look_is_stopped"
mkdir "$WORK/lone"
printf ':\n%.0s' {1..40} >"$WORK/lone/acts.sh"
echo 'echo acted' >>"$WORK/lone/acts.sh"
assert_equals "did not look for its folder" "$(REPO_ROOT="$WORK" folder_of lone/acts.sh)" "long before its end"

for script in $SCRIPTS; do
  # It needs bash 4 and says so before it looks.
  [[ "${BASH_VERSINFO[0]}:$script" != 3:*/rebuild-themes.sh ]] || continue
  test_start "a_bare_name_finds_the_folder_of_${script//[^a-z0-9]/_}"
  assert_equals "$REPO_ROOT/${script%/*}" "$(folder_of "$script")" "$script knows where it is"
done

print_summary
