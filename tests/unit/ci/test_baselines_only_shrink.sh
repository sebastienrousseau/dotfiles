#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/ci/check-baseline-shrink.py in a small repository: a limit that was
# raised, or a new row, fails with its name; a lower one, or none, passes.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "baselines_only_shrink"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/baselines_only_shrink.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
R="$WORK/repo"
mkdir -p "$R/tools/ci"
cp "$REPO_ROOT/tools/ci/check-baseline-shrink.py" "$R/tools/ci/"
printf '# limits\n12 20 a.sh:one\n15 30 a.sh:two\n\n11 b.sh:three\n' >"$R/limits.txt"
git -C "$R" init -q
git -C "$R" add -A
git -C "$R" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm base
# shrinks FILE...: sets OUT and RC.
shrinks() {
  RC=0
  OUT="$(cd "$R" && "$PYTHON" tools/ci/check-baseline-shrink.py --base HEAD "$@" 2>&1)" || RC=$?
}

test_start "a_baseline_may_shrink"
shrinks limits.txt
assert_equals "0|baseline shrink check: 1 file(s), 0 problem(s)" "$RC|$OUT" "the same is no growth"
printf '# limits\n12 19 a.sh:one\n' >"$R/limits.txt"
shrinks limits.txt
assert_equals "0" "$RC" "nor are fewer rows with a lower value"

test_start "a_baseline_may_not_grow"
printf '13 21 a.sh:one\n15 30 a.sh:two\n11 5 b.sh:three\n1 c.sh:new\n' >"$R/limits.txt"
shrinks limits.txt
assert_equals "1|  limits.txt: new row c.sh:new
  limits.txt: a.sh:one raised (column 1 12->13, column 2 20->21)
  limits.txt: b.sh:three raised (column count changed)
baseline shrink check: 1 file(s), 3 problem(s)" "$RC|$OUT" "each growth is named"

test_start "a_new_baseline_has_nothing_to_be_compared_with"
printf '9 d.sh:four\n' >"$R/new.txt"
shrinks new.txt
assert_equals "0|new.txt: not in HEAD; new baseline, not compared
baseline shrink check: 1 file(s), 0 problem(s)" "$RC|$OUT" "and says so"

print_summary
