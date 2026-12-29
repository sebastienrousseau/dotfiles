#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The scheduled maintenance job against the real scheduler: `dot system
# schedule set daily` installs it in launchd (macOS) or the systemd user
# manager (Linux), the scheduler itself runs it, the run exits 0, and
# `set off` removes it again. It changes the user's real agents, so it runs
# only with DOT_SCHEDULE_LIVE=1, on CI runners (cross-platform-test.yml).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
# assertions.sh drops the inherited XDG directories, XDG_RUNTIME_DIR with
# them, but `systemctl --user` reaches the user manager through it: this test
# drives the real scheduler, so it keeps the session's runtime dir.
session_runtime_dir="${XDG_RUNTIME_DIR:-}"
# The scheduler reads its jobs from the real home, so it is no throwaway one
# here (home_env.sh). Only a CI runner sets DOT_SCHEDULE_LIVE.
[[ "${DOT_SCHEDULE_LIVE:-0}" != 1 ]] || export DOT_TEST_HOME="$HOME"
source "$SCRIPT_DIR/../framework/assertions.sh"

if [[ "${DOT_SCHEDULE_LIVE:-0}" != 1 ]]; then
  test_skip "DOT_SCHEDULE_LIVE is not set"
  echo "RESULTS:0:0:0"
  exit 0
fi
[[ -n "$session_runtime_dir" ]] && export XDG_RUNTIME_DIR="$session_runtime_dir"

DOT="$REPO_ROOT/bin/dot"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/dot/system"
LABEL="com.sebastienrousseau.dot-maintenance"
rm -f "$STATE/last-run"

# kick: have the scheduler start the job now, the way its timer would.
kick() {
  if [[ "$(uname -s)" == Darwin ]]; then
    launchctl kickstart "gui/$(id -u)/$LABEL"
  else
    systemctl --user start dot-maintenance.service
  fi
}

test_start "the_scheduler_runs_the_job"
rc=0
"$DOT" system schedule set daily || rc=$?
assert_equals "0" "$rc" "set daily installs the job"
assert_contains " loaded" "$("$DOT" system schedule list)" "the scheduler has it"
kick
for _ in $(seq 1 60); do
  [[ -s "$STATE/last-run" ]] && break
  sleep 2
done
assert_file_exists "$STATE/last-run" "the job ran"
assert_contains ", exit 0" "$("$DOT" system status)" "and exited 0"
sed 's/^/    /' "$STATE/last-run.log" 2>/dev/null || true

test_start "off_removes_the_job"
# last-run is the job's last write, but the job holds the system lock until
# its process exits: `set off` waits for it rather than meeting "busy".
rc=0
DOT_LOCK_WAIT=60 "$DOT" system schedule set off >/dev/null || rc=$?
assert_equals "0" "$rc" "set off succeeds once the run lets go of the lock"
assert_contains "not loaded" "$("$DOT" system schedule list)" "the scheduler no longer has it"

echo ""
print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
