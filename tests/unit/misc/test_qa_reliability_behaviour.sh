#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

audit_script="$REPO_ROOT/scripts/qa/reliability-audit.sh"

make_stub_repo() {
  local dir
  dir="$(mktemp -d)"
  mkdir -p "$dir/scripts/qa" "$dir/tests/framework" "$dir/tests/unit/dot-cli" "$dir/examples"
  trace_copy "$audit_script" "$dir/scripts/qa/reliability-audit.sh"

  cat >"$dir/tests/framework/test_runner.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'test_runner:%s\n' "$*" >>"${LOG_FILE:?}"
[[ -z "${TEST_FILES_FROM:-}" ]] || sed 's/^/file:/' "$TEST_FILES_FROM" >>"${LOG_FILE:?}"
exit "${RUNNER_RC:-0}"
EOF
  chmod +x "$dir/tests/framework/test_runner.sh"

  cat >"$dir/tests/framework/module_coverage.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'module_coverage:%s\n' "${MIN_COVERAGE:-unset}" >>"${LOG_FILE:?}"
EOF
  chmod +x "$dir/tests/framework/module_coverage.sh"

  cat >"$dir/scripts/qa/validate-examples.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'validate_examples\n' >>"${LOG_FILE:?}"
EOF
  chmod +x "$dir/scripts/qa/validate-examples.sh"

  cat >"$dir/scripts/qa/docs-coverage.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'docs_coverage\n' >>"${LOG_FILE:?}"
EOF
  chmod +x "$dir/scripts/qa/docs-coverage.sh"

  cat >"$dir/scripts/qa/traceability-coverage.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'traceability_coverage\n' >>"${LOG_FILE:?}"
EOF
  chmod +x "$dir/scripts/qa/traceability-coverage.sh"

  printf '%s\n' "$dir"
}

test_start "qa_reliability_quick_skips_integration"
stub_repo="$(make_stub_repo)"
log_file="$stub_repo/run.log"
if LOG_FILE="$log_file" bash "$stub_repo/scripts/qa/reliability-audit.sh" --quick >/dev/null 2>&1; then
  if grep -q "test_runner:--jobs auto" "$log_file" && ! grep -q "test_runner:.* -i" "$log_file" && grep -q "docs_coverage" "$log_file" && grep -q "traceability_coverage" "$log_file"; then
    ((TESTS_PASSED++))
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: quick mode runs unit path with docs and traceability coverage"
  else
    ((TESTS_FAILED++))
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: quick mode should skip integration runner and include docs plus traceability coverage"
  fi
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: quick mode exited non-zero"
fi
rm -rf "$stub_repo"

# ── quick: the tests of what changed ──
stub_repo="$(make_stub_repo)"
log_file="$stub_repo/run.log"
mkdir -p "$stub_repo/tests/unit/dot-cli" "$stub_repo/tests/unit/ops" "$stub_repo/scripts/ops"
echo 'bash scripts/ops/heal-it.sh' >"$stub_repo/tests/unit/ops/test_healing.sh"
echo 'bash bin/dot' >"$stub_repo/tests/unit/dot-cli/test_dot.sh"
echo 'bash other.sh' >"$stub_repo/tests/unit/ops/test_other.sh"
echo ok >"$stub_repo/scripts/ops/heal-it.sh"
git -C "$stub_repo" init -q
git -C "$stub_repo" add -A
git -C "$stub_repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm base
quick() {
  : >"$log_file"
  LOG_FILE="$log_file" bash "$stub_repo/scripts/qa/reliability-audit.sh" --quick >/dev/null 2>&1
  sed -n 's/^file://p' "$log_file" | tr '\n' ' '
}
echo run.log >"$stub_repo/.git/info/exclude"
test_start "quick_runs_the_command_s_tests_when_nothing_changed"
assert_equals "tests/unit/dot-cli/test_dot.sh " "$(quick)" "those of dot"
test_start "quick_runs_the_tests_that_name_a_changed_file"
echo changed >>"$stub_repo/scripts/ops/heal-it.sh"
assert_equals "tests/unit/ops/test_healing.sh " "$(quick)" "and no other"
test_start "quick_runs_a_changed_test_and_a_new_one"
echo true >>"$stub_repo/tests/unit/ops/test_other.sh"
echo true >"$stub_repo/tests/unit/ops/test_new.sh"
assert_equals "tests/unit/ops/test_healing.sh tests/unit/ops/test_new.sh tests/unit/ops/test_other.sh " "$(quick)" "committed or not"
test_start "quick_looks_for_names_of_four_letters_and_more"
git -C "$stub_repo" checkout -q -- .
rm "$stub_repo/tests/unit/ops/test_new.sh"
echo 'bash a.sh; cat abc' >"$stub_repo/tests/unit/ops/test_short.sh"
git -C "$stub_repo" add -A
git -C "$stub_repo" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm short
echo ok >"$stub_repo/scripts/abc"
assert_equals "tests/unit/dot-cli/test_dot.sh " "$(quick)" "three would be in every test"
echo ok >"$stub_repo/scripts/a.sh"
assert_equals "tests/unit/ops/test_short.sh " "$(quick)" "four are looked for"
test_start "scripts_that_cannot_all_be_listed_fail_the_audit"
mkdir "$stub_repo/half"
printf '#!/bin/sh\nexit 1\n' >"$stub_repo/half/find"
chmod +x "${stub_repo:?}/half/find"
rc=0
said="$(PATH="$stub_repo/half:$PATH" LOG_FILE="$log_file" bash "$stub_repo/scripts/qa/reliability-audit.sh" --quick 2>&1)" || rc=$?
assert_equals "1" "$rc" "it stops"
assert_contains "the syntax check is not complete" "$said" "and says why"
test_start "quick_fails_when_a_test_does"
rc=0
LOG_FILE="$log_file" RUNNER_RC=3 bash "$stub_repo/scripts/qa/reliability-audit.sh" --quick >/dev/null 2>&1 || rc=$?
assert_equals "3" "$rc" "with the runner's status"
rm -rf "${stub_repo:?}"

test_start "qa_reliability_with_integration_runs_integration"
stub_repo="$(make_stub_repo)"
log_file="$stub_repo/run.log"
if LOG_FILE="$log_file" bash "$stub_repo/scripts/qa/reliability-audit.sh" --with-integration >"$log_file.out" 2>&1; then
  if grep -q "test_runner:--jobs auto --integration-only" "$log_file" && grep -q "docs_coverage" "$log_file" && grep -q "traceability_coverage" "$log_file"; then
    ((TESTS_PASSED++))
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: integration flag runs integration-only suite with docs and traceability coverage"
  else
    ((TESTS_FAILED++))
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: integration flag should run integration suite with docs and traceability coverage"
  fi
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: integration mode exited non-zero"
  cat "$log_file.out"
fi
rm -rf "$stub_repo"

test_start "two_halves_are_the_whole_suite"
stub_repo="$(make_stub_repo)"
log_file="$stub_repo/run.log"
mkdir -p "$stub_repo/tests/regression"
for name in unit/dot-cli/test_a unit/dot-cli/test_b unit/dot-cli/test_c regression/test_d; do echo true >"$stub_repo/tests/$name.sh"; done
audit() { LOG_FILE="$log_file" bash "$stub_repo/scripts/qa/reliability-audit.sh" "$@" 2>&1; }
audit --unit-only --half 1 >/dev/null
assert_equals "tests/regression/test_d.sh tests/unit/dot-cli/test_b.sh" "$(sed -n 's/^file://p' "$log_file" | paste -sd ' ' -)" "the first has every other file"
assert_contains "docs_coverage" "$(cat "$log_file")" "and the checks beside the tests"
: >"$log_file"
audit --half 2 >/dev/null
assert_equals "test_runner:--jobs auto
file:tests/unit/dot-cli/test_a.sh
file:tests/unit/dot-cli/test_c.sh" "$(cat "$log_file")" "the second has the others, and nothing else"
rc=0
RUNNER_RC=3 audit --half 2 >/dev/null || rc=$?
assert_equals "3" "$rc" "a test that fails fails it"
rc=0
out="$(audit --half 3)" || rc=$?
assert_equals "1|--half takes 1 or 2" "$rc|$out" "there is no third"
rm -rf "${stub_repo:?}"

test_start "a_list_of_scripts_that_breaks_off_fails"
stub_repo="$(make_stub_repo)"
mkdir -p "${stub_repo:?}/half"
printf '#!/bin/sh\n[ -z "${IN_STUB:-}" ] || exit 99\nexport IN_STUB=1\n"%s" "$@" | head -n 1\nexit 2\n' "$(type -P find)" >"${stub_repo:?}/half/find"
chmod +x "${stub_repo:?}/half/find"
rc=0
out="$(PATH="$stub_repo/half:$PATH" LOG_FILE="$stub_repo/run.log" \
  bash "$stub_repo/scripts/qa/reliability-audit.sh" --quick 2>&1)" || rc=$?
rm -rf "${stub_repo:?}"
assert_not_equals "0" "$rc" "scripts that nobody read are not fine"
assert_contains "the syntax check is not complete" "$out" "and it says so"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
