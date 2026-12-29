#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# myproc lists the processes of $USER with a real ps, and hands its own
# arguments to it.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$REPO_ROOT/defaults/.chezmoitemplates/functions/system/myproc.sh"

USER="$(id -un)"
out="$(myproc)"
test_start "myproc_lists_this_process"
assert_equals "$$" "$(awk -v pid="$$" '$1 == pid { print $1 }' <<<"$out")" "this shell is in the list"
test_start "myproc_shows_the_columns"
assert_true '[[ "$out" == *PID*CPU*MEM*TIME*C* ]]' "with what each costs"

test_start "myproc_passes_its_arguments"
ps() { printf '%s ' "$@"; }
assert_equals "-c -u $USER -o pid,%cpu,%mem,start,time,command " "$(myproc -c)" "before its own"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
