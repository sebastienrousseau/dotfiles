#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Behavioural guards for P1.35 wave 6 refactored shell helpers.
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/p1-35-w6.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1. check-shell-preamble.sh: exempt path passes; bash script with only `set -eu` fails
test_start "preamble_exempt_path_and_bash_pipefail_enforcement"
mkdir -p "$WORK/repo/tests" "$WORK/repo/bin"
printf '#!/usr/bin/env bash\necho ok\n' >"$WORK/repo/tests/exempt.sh"
printf '#!/usr/bin/env bash\nset -euo pipefail\necho ok\n' >"$WORK/repo/bin/good.sh"
printf '#!/bin/sh\nset -eu\necho ok\n' >"$WORK/repo/bin/good-sh.sh"
printf '#!/usr/bin/env bash\nset -euo\necho ok\n' >"$WORK/repo/bin/no-pipefail.sh"

(cd "$WORK/repo" && bash "$REPO_ROOT/tools/ci/check-shell-preamble.sh" tests/exempt.sh bin/good.sh bin/good-sh.sh >/dev/null)
assert_equals 0 $? "exempt tests/* path, bash strict, and sh set -eu pass"

rc=0
(cd "$WORK/repo" && bash "$REPO_ROOT/tools/ci/check-shell-preamble.sh" bin/no-pipefail.sh >/dev/null 2>&1) || rc=$?
assert_equals 1 "$rc" "bash script missing -o pipefail fails preamble check"

# 2. enforce-policies.sh catches world-writable and exec text files independently
test_start "enforce_policies_catches_world_writable_and_exec_text"
_run_pol_repo() {
  local dir="$1" file="$2" mode="$3"
  mkdir -p "$dir/plugins/security/libexec" "$dir/lib/dot" "$WORK/pol-home"
  cp "$REPO_ROOT/plugins/security/libexec/enforce-policies.sh" "$REPO_ROOT"/plugins/security/libexec/policy-{checks,files}.sh "$dir/plugins/security/libexec/"
  cp "$REPO_ROOT/lib/dot/"ui*.sh "$dir/lib/dot/"
  git -C "$dir" init -q
  printf '#!/usr/bin/env bash\nset -euo pipefail\necho a\n' >"$dir/$file"
  chmod "$mode" "$dir/$file"
  git -C "$dir" add "$file"
  HOME="$WORK/pol-home" XDG_STATE_HOME="$WORK/pol-home/state" bash "$dir/plugins/security/libexec/enforce-policies.sh" >"$WORK/pol.out" 2>&1
}

rc=0
_run_pol_repo "$WORK/pol-ww" "world.sh" 666 || rc=$?
assert_not_equals 0 "$rc" "world-writable file alone fails enforce-policies"
assert_contains "World-writable file: world.sh" "$(cat "$WORK/pol.out")" "for that reason"

rc=0
_run_pol_repo "$WORK/pol-ex" "readme.md" 755 || rc=$?
assert_not_equals 0 "$rc" "executable text file alone fails enforce-policies"
assert_contains "Executable text file: readme.md" "$(cat "$WORK/pol.out")" "for that reason"

# 3. agent.sh::cmd_mode dispatches list and rejects unknown subcommand
test_start "agent_cmd_mode_dispatch_and_rejects_unknown"
rc=0
HOME="$WORK/pol-home" bash -c '
  source "'"$REPO_ROOT"'/plugins/agent/libexec/agent.sh"
  _agent_assert_dependencies() { :; }
  cmd_mode bogus_subcommand
' >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "cmd_mode rejects unknown subcommand with exit 1"
list_out="$(
  HOME="$WORK/pol-home" bash -c '
    source "'"$REPO_ROOT"'/plugins/agent/libexec/agent.sh"
    _agent_assert_dependencies() { :; }
    _agent_mode_list() { echo "CALLED_LIST"; }
    _agent_mode_current() { echo "CALLED_CURRENT"; }
    cmd_mode list
  '
)"
assert_equals "CALLED_LIST" "$list_out" "cmd_mode list dispatches to _agent_mode_list"

print_summary
