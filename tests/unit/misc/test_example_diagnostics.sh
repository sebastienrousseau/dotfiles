#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# examples/example-diagnostics.sh reads every script of dot doctor with
# bash -n, and ends with an error at one that bash cannot read.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/example-diagnostics.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/examples" "$WORK/plugins/doctor/libexec"
cp "$REPO_ROOT/examples/example-diagnostics.sh" "$WORK/examples/"
printf 'echo ok\n' >"$WORK/plugins/doctor/libexec/good.sh"
example() {
  RC=0
  OUT="$(bash "$WORK/examples/example-diagnostics.sh" 2>&1)" || RC=$?
}

test_start "scripts_that_can_be_read_pass"
example
assert_equals "0" "$RC" "it ends well"
assert_contains "All 1 diagnostic scripts pass syntax check." "$OUT" "and says how many it read"

test_start "one_that_cannot_be_read_is_named"
printf 'if true; then\n' >"$WORK/plugins/doctor/libexec/bad.sh"
example
assert_equals "1" "$RC" "that is an error"
assert_contains "FAIL: $WORK/plugins/doctor/libexec/bad.sh" "$OUT" "with its name"

print_summary
