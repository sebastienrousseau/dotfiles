#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# shellcheck disable=SC1090,SC1091
# Every background job that the dotfiles can install is one that `dot doctor`
# looks at (the two lists in plugins/doctor/libexec/diagnose/jobs.sh): a job that is new in
# defaults/ or in a plugin fails here until it is on them.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$REPO_ROOT/plugins/doctor/libexec/diagnose/jobs.sh"

names() { sort | paste -sd' ' -; }

test_start "each_launchd_agent"
labels="$({
  find "$REPO_ROOT/defaults/private_Library/LaunchAgents" -name '*.plist*' |
    sed -n 's/.*com\.sebastienrousseau\.\(.*\)\.plist.*/\1/p'
  sed -n 's/^DOT_[A-Z_]*LABEL="com\.sebastienrousseau\.\(.*\)"$/\1/p' "$REPO_ROOT"/plugins/*/libexec/*/*.sh
} | names)"
assert_equals "$labels" "$(tr ' ' '\n' <<<"$DOCTOR_LAUNCHD_JOBS" | names)" "is on the list of dot doctor"

test_start "each_systemd_service"
units="$({
  find "$REPO_ROOT/defaults/dot_config/systemd/user" -name '*.service' ! -name 'remove_*' |
    sed 's/.*\/\(.*\)\.service$/\1/'
  sed -n 's/^DOT_[A-Z_]*UNIT="\([a-z-]*\)[."].*$/\1/p' "$REPO_ROOT"/plugins/*/libexec/*/*.sh
} | names)"
assert_equals "$units" "$(tr ' ' '\n' <<<"$DOCTOR_SYSTEMD_JOBS" | names)" "is on the list of dot doctor"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
