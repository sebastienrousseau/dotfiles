#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-bench-validity.py (P1.47).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-bench-validity.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/bench-valid.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "repo_benches_pass_validity_check"
python3 "$CHECK" --repo "$REPO_ROOT" >/dev/null 2>&1
assert_equals 0 $? "all tracked benchmark scripts pass"

test_start "hyperfine_ignore_failure_flag_is_rejected"
printf '#!/usr/bin/env bash\nhyperfine -N -i --runs 5 "true"\n' >"$WORK/bad.sh"
err="$(python3 "$CHECK" "$WORK/bad.sh" 2>&1)"
rc=$?
assert_equals 1 "$rc" "hyperfine -i fails validity check"
assert_contains "hides crashes" "$err" "explains the violation"

test_start "commented_hyperfine_line_is_ignored"
printf '#!/usr/bin/env bash\n# hyperfine -i is forbidden\nhyperfine -N --runs 5 "true"\n' >"$WORK/good.sh"
python3 "$CHECK" "$WORK/good.sh" >/dev/null 2>&1
assert_equals 0 $? "clean hyperfine invocation passes"

test_summary
