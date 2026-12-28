#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tools/ci/bench-devcontainer.sh (plan P1.45): times devcontainer up and
# make test-quick inside it, against stand-ins for devcontainer and docker.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bench-devc.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
STUBS="$WORK/stubs"
mkdir -p "$STUBS" "$WORK/repo"
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
cat >"$STUBS/devcontainer" <<'EOF2'
#!/bin/sh
echo "$*" >>"$LOG"
case "$1" in
  up) sleep "${UP_SECS:-0}"; echo "up output"; exit "${UP_RC:-0}" ;;
  exec) echo "test output"; exit "${EXEC_RC:-0}" ;;
esac
EOF2
cat >"$STUBS/docker" <<'EOF2'
#!/bin/sh
[ -n "${IMAGES-unset}" ] || exit 0
[ "${IMAGES-unset}" != unset ] || exit 1
printf '%s\n' $IMAGES
EOF2
chmod +x "$STUBS/devcontainer" "$STUBS/docker"

# bench [VAR=value...] -- ARGS...: sets RC, OUT (stdout and stderr) and
# SUMMARY, what the job summary got.
bench() {
  local vars=()
  while [[ "$1" != -- ]]; do
    vars+=("$1")
    shift
  done
  shift
  : >"$WORK/log"
  rm -f "$WORK/summary"
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$WORK" PATH="$STUBS:/usr/bin:/bin" LOG="$WORK/log" \
    GITHUB_STEP_SUMMARY="$WORK/summary" ${vars[@]+"${vars[@]}"} \
    bash "$REPO_ROOT/tools/ci/bench-devcontainer.sh" --workspace "$WORK/repo" "$@" 2>&1)" || RC=$?
  SUMMARY="$(cat "$WORK/summary" 2>/dev/null)"
}

test_start "it_starts_the_container_and_runs_the_quick_tests_in_it"
bench IMAGES= -- --budget-sec 60
assert_equals "0" "$RC" "within the budget: $OUT"
assert_equals "up --workspace-folder $WORK/repo --remove-existing-container
exec --workspace-folder $WORK/repo make test-quick" "$(cat "$WORK/log")" "a new container, then the tests in it"
assert_contains "test output" "$OUT" "their output reaches the log"
assert_contains '| `devcontainer up` | 0m ' "$SUMMARY" "the summary times the start"
assert_contains '| `make test-quick` | 0m ' "$SUMMARY" "and the tests"
assert_contains '| Total |' "$SUMMARY" "and both"
assert_contains "Budget: 1m 00s" "$SUMMARY" "against the budget"
assert_contains "Images on the machine before: 0" "$SUMMARY" "and shows that nothing was cached"

test_start "over_the_budget_fails"
bench UP_SECS=2 -- --budget-sec 1
assert_equals "1" "$RC" "two seconds or more is over one"
assert_contains "over the budget" "$SUMMARY" "the summary says why"
assert_contains "exec " "$(cat "$WORK/log")" "both were still timed"

test_start "no_budget_reports_and_says_so"
bench UP_SECS=1 -- --budget-sec 0
assert_equals "0" "$RC" "nothing to exceed"
assert_contains "Budget: not set" "$SUMMARY" "not silently a pass"
bench --
assert_contains "Budget: not set" "$SUMMARY" "the default"

test_start "a_failure_is_never_a_time"
bench UP_RC=3 -- --budget-sec 60
assert_equals "1" "$RC" "the container did not start"
assert_contains "failed (exit 3)" "$SUMMARY" "recorded as a failure"
assert_not_contains "exec " "$(cat "$WORK/log")" "no tests without a container"
assert_contains '| `make test-quick` | not run |' "$SUMMARY" "which the summary says"
bench EXEC_RC=2 -- --budget-sec 60
assert_equals "1" "$RC" "the tests failed"
assert_contains "failed (exit 2)" "$SUMMARY" "recorded as a failure"

test_start "a_warm_machine_is_told_apart"
bench "IMAGES=a b b" -- --budget-sec 60
assert_contains "Images on the machine before: 2" "$SUMMARY" "cached images make it faster"
bench -- --budget-sec 60
assert_contains "Images on the machine before: unknown" "$SUMMARY" "docker gave no answer"

test_start "usage_errors"
for a in "--bogus" "--bogus 3" "--budget-sec" "--budget-sec soon" "--budget-sec -1" "--workspace"; do
  bench -- $a
  assert_equals "2" "$RC" "$a"
done
mv "$STUBS/devcontainer" "$WORK/gone"
bench -- --budget-sec 60
assert_equals "2" "$RC" "no devcontainer command"
assert_contains "devcontainer" "$OUT" "names it"

print_summary
