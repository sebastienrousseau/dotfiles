#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: 7539a507 (test_run_coverage.sh's signing fixture commit)
# The v0.2.562 pre-push suite timed out on test_run_coverage.sh (900 s).
#
# The developer's shells point SSH_AUTH_SOCK at Secretive, whose keys sign
# only after a Touch ID prompt, and their git config signs every commit. A
# test that made a fixture commit without --no-gpg-sign therefore asked for
# Touch ID and waited; run from the push script, which exports the
# Secretive socket, nobody answered and the file hit its timeout. CI
# runners have no agent, so CI never saw it.
#
# The framework now drops the inherited SSH_AUTH_SOCK when it is sourced,
# so a test reaches no agent unless it starts or names one itself. Checked
# with a real ssh-agent: after sourcing, ssh-add cannot connect to it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"

# A short socket path: macOS caps a UNIX socket path at 104 bytes.
AGENT_DIR="$(mktemp -d /tmp/agent.XXXXXX)"
agent_pid=""
cleanup() {
  [[ -z "$agent_pid" ]] || kill "$agent_pid" 2>/dev/null
  rm -rf "$AGENT_DIR"
}
trap cleanup EXIT
if command -v ssh-agent >/dev/null 2>&1 && command -v ssh-add >/dev/null 2>&1; then
  eval "$(ssh-agent -a "$AGENT_DIR/s" -s)" >/dev/null
  agent_pid="${SSH_AGENT_PID:-}"
fi

# ssh-add -l: 0 or 1 reached the agent (keys, or none); 2 found no agent.
reach() {
  bash -s "$REPO_ROOT" <<'PROBE'
source "$1/tests/framework/assertions.sh"
ssh-add -l >/dev/null 2>&1
printf '%s' "$?"
PROBE
}

source "$SCRIPT_DIR/../framework/assertions.sh"

test_start "framework_drops_inherited_ssh_agent"
if [[ -z "$agent_pid" ]]; then
  assert_true "true" "skipped: no ssh-agent on this host"
else
  assert_equals "2" "$(SSH_AUTH_SOCK="$AGENT_DIR/s" reach)" \
    "a test cannot reach the agent of the shell that started it"
fi

print_summary
