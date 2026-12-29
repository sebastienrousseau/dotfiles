#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The table of agentic risks in docs/AI.md ("Risks and controls"): one row for
# each of ASI01 to ASI10; a control names the tests that show it, and each is
# there; a risk without a control says so and names none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-risks.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# faults FILE: what is wrong with the table in FILE, one line each; its links
# are read from docs/.
faults() {
  local id control gap shown link want=1
  while IFS='|' read -r _ id control gap shown _; do
    id="${id# }"
    [[ "${id%% *}" == "$(printf 'ASI%02d' "$want")" ]] || echo "row $want is ${id%% *}"
    want=$((want + 1))
    [[ -n "${gap// /}" ]] || echo "${id%% *} does not say what is not covered"
    if [[ "$control" == " Not covered " ]]; then
      [[ "$shown" == " none " ]] || echo "${id%% *} is not covered and names a test"
      continue
    fi
    [[ "$shown" == *"]("* ]] || echo "${id%% *} names no test"
    while IFS= read -r link; do
      [[ "$link" == *test* && -f "$REPO_ROOT/docs/$link" ]] || echo "${id%% *}: no test $link"
    done < <(grep -oE '\]\([^)]+\)' <<<"$shown" | sed 's/^](//; s/)$//')
  done < <(grep '^| ASI' "$1")
  [[ "$want" == 11 ]] || echo "$((want - 1)) rows, not 10"
}

test_start "every_agentic_risk_has_its_control_and_its_test"
assert_equals "" "$(faults "$REPO_ROOT/docs/AI.md")" "docs/AI.md"

test_start "a_table_that_lost_something_is_found"
sed 's#test_agent_suspend.sh#test_gone.sh#' "$REPO_ROOT/docs/AI.md" >"$WORK/gone.md"
assert_equals "ASI08: no test ../tests/unit/dot-cli/test_gone.sh
ASI10: no test ../tests/unit/dot-cli/test_gone.sh" "$(faults "$WORK/gone.md")" "a test that is not there"
sed '/^| ASI04/d' "$REPO_ROOT/docs/AI.md" >"$WORK/short.md"
assert_contains "9 rows, not 10" "$(faults "$WORK/short.md")" "a risk that is missing"
sed '/^| ASI05/s/| \[sandbox\][^|]*|$/| none |/' "$REPO_ROOT/docs/AI.md" >"$WORK/none.md"
assert_equals "ASI05 names no test" "$(faults "$WORK/none.md")" "a control nothing shows"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
