#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression for: 125ee036 (P1.37 / F8)
# Regression: guard the test-framework invariant `TESTS_RUN == TESTS_PASSED + TESTS_FAILED`
# without re-running every regression suite (~147 s wasted per pass).
# When INVARIANT_RESULTS_DIR is provided by test_runner.sh, every recorded
# regression RESULTS: line is checked directly. Always verifies that
# test_runner.sh with DOT_CHECK_RESULTS_INVARIANT=1 accepts a balanced fixture
# and rejects a miscounted fixture (RESULTS:1:2:0).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-inv.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/tests/unit"
cp -R "$REPO_ROOT/tests/framework" "$WORK/tests/framework"
cat >"$WORK/tests/unit/test_balanced.sh" <<'SH'
#!/usr/bin/env bash
echo "RESULTS:2:2:0"
SH
cat >"$WORK/tests/unit/test_miscounted.sh" <<'SH'
#!/usr/bin/env bash
echo "RESULTS:1:2:0"
SH
chmod +x "$WORK/tests/unit/test_balanced.sh" "$WORK/tests/unit/test_miscounted.sh"

test_start "runner_accepts_balanced_results_invariant"
DOT_CHECK_RESULTS_INVARIANT=1 bash "$WORK/tests/framework/test_runner.sh" --unit-only balanced >/dev/null 2>&1
assert_equals 0 $? "balanced fixture (RESULTS:2:2:0) passes"

test_start "runner_rejects_miscounted_results_invariant"
out="$(DOT_CHECK_RESULTS_INVARIANT=1 bash "$WORK/tests/framework/test_runner.sh" --unit-only miscounted 2>&1)"
rc=$?
assert_equals 1 "$rc" "miscounted fixture (RESULTS:1:2:0) fails"
assert_contains "RESULTS invariant broken" "$out" "failure message names the invariant"

# A test that changes the repository it runs from fails the run, although each
# of its assertions passed.
FAKE="$WORK/repo"
mkdir -p "$FAKE/tests/unit"
cp -R "$REPO_ROOT/tests/framework" "$FAKE/tests/framework"
fake_git() {
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$FAKE" \
    -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"
}
# touches NAME COMMAND...: a passing test that runs git COMMAND in the repository.
touches() {
  local name="$1"
  shift
  {
    printf '#!/usr/bin/env bash\ncd "$REPO_ROOT" || exit 1\necho edit >>file.txt\n'
    printf 'git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false %s\n' "$*"
    printf 'echo "RESULTS:1:1:0"\n'
  } >"$FAKE/tests/unit/test_$name.sh"
}
touches status status
touches commit "commit -qam moved"
touches stash "stash push -q"
touches branch "checkout -qb other"
fake_git init -q -b main
echo one >"$FAKE/file.txt"
fake_git add -A
fake_git commit -qm one
run_fake() {
  rc=0
  out="$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 REPO_ROOT='' \
    bash "$FAKE/tests/framework/test_runner.sh" --unit-only "$1" 2>&1)" || rc=$?
}

test_start "runner_accepts_a_test_that_leaves_the_repository_alone"
run_fake status
assert_equals 0 "$rc" "an edit in the working tree is not the runner's business"

for what in commit:commit stash:stash branch:branch; do
  test_start "runner_rejects_a_test_that_changes_the_${what#*:}"
  run_fake "${what%:*}"
  assert_equals 1 "$rc" "the run fails"
  assert_contains "This repository changed while the tests ran" "$out" "and says why"
  assert_contains "now:     ${what#*:}: " "$out" "and what"
done

test_start "runner_ignores_the_stashes_of_another_worktree"
fake_git worktree add -q -b elsewhere "$WORK/elsewhere" >/dev/null 2>&1
{
  printf '#!/usr/bin/env bash\ncd "%s" && echo edit >>file.txt &&\n' "$WORK/elsewhere"
  printf '  git -c user.name=t -c user.email=t@example.invalid stash push -q\necho "RESULTS:1:1:0"\n'
} >"$FAKE/tests/unit/test_elsewhere.sh"
run_fake elsewhere
assert_equals 0 "$rc" "worktrees share one stash list"
assert_contains "elsewhere" "$(fake_git stash list)" "(it did stash there)"

if [[ -n "${INVARIANT_RESULTS_DIR:-}" && -d "$INVARIANT_RESULTS_DIR" ]]; then
  for out_file in "$INVARIANT_RESULTS_DIR"/test_*.sh.out; do
    [[ -f "$out_file" ]] || continue
    suite_name="$(basename "$out_file" .out)"
    [[ "$suite_name" == "test_test_framework_invariants.sh" ]] && continue
    test_start "recorded_invariant_${suite_name%.sh}"
    results="$(grep -oE 'RESULTS:[0-9]+:[0-9]+:[0-9]+' "$out_file" | tail -1 || true)"
    if [[ -z "$results" ]]; then
      assert_equals "RESULTS:..." "" "$suite_name emitted no RESULTS line"
      continue
    fi
    IFS=':' read -r _ run passed failed <<<"$results"
    assert_equals "$run" "$((passed + failed))" "$suite_name: $run == $passed + $failed"
  done
fi

echo "RESULTS:$((TESTS_PASSED + TESTS_FAILED)):$TESTS_PASSED:$TESTS_FAILED"
exit "$TESTS_FAILED"
