#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# tools/ci/run-coverage.sh, the xtrace-based bash coverage runner: run it on
# a tiny fixture project and check the lcov report it writes, instead of
# grepping the runner for PS4=, BASH_ENV= and friends.
#
# The fixture script has a line inside a command substitution, a line in a
# subshell and a function no test calls; one test in unit/ and one with the
# same file name in regression/ each call a different function.
#
# Under a coverage sweep the runner is itself traced: it gives its tests a
# trace file of their own, so the two do not mix. What the sweep exports for
# its workers is unset here, or the inner run would take it as settings.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

RUNNER="$REPO_ROOT/tools/ci/run-coverage.sh"

unset COV_TRACE_DIR COV_STATUS_DIR COV_PS4 COV_BASH_ENV COV_TESTS_DIR COV_TEST_TIMEOUT COV_TIMEOUT_CMD COV_SKIP_TESTS

if ! command -v git >/dev/null 2>&1; then
  test_start "run_coverage_fixture_skipped"
  test_skip "git is not installed"
  print_summary
  exit 0
fi

# A short physical path: the runner reports physical paths, and macOS
# /bin/bash 3.2 truncates the expanded PS4 at 100 characters, so a deep
# TMPDIR (/private/var/folders/...) mangles records and the runner, by
# design, refuses to report.
FX="$(cd "$(mktemp -d /tmp/rcov.XXXXXX)" && pwd -P)"
trap 'rm -rf "$FX"' EXIT
mkdir -p "$FX/repo/scripts" "$FX/repo/tests/unit" "$FX/repo/tests/regression"
cat >"$FX/repo/scripts/lib.sh" <<'LIB'
#!/usr/bin/env bash
subst_line() {
  local v
  v="$(printf 'in-subst')"
  printf '%s\n' "$v"
}
subshell_line() {
  (printf 'in-subshell\n')
}
never_called() {
  printf 'never\n'
}
LIB
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/../../scripts/lib.sh"\nsubst_line >/dev/null\necho "RESULTS:1:1:0"\n' \
  >"$FX/repo/tests/unit/test_lib.sh"
printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/../../scripts/lib.sh"\nsubshell_line >/dev/null\necho "RESULTS:1:1:0"\n' \
  >"$FX/repo/tests/regression/test_lib.sh"
chmod +x "$FX"/repo/tests/*/*.sh "$FX/repo/scripts/lib.sh"
(cd "$FX/repo" && git init -q . && git add -A && git -c user.email=t@example.com -c user.name=t -c commit.gpgsign=false commit -qm fixture)

# run_cov <out-dir> <min-pct>: run the runner on the fixture.
run_cov() {
  COV_RC=0
  env REPO_ROOT="$FX/repo" TESTS_DIR="$FX/repo/tests" COVERAGE_DIR="$FX/$1" \
    COV_INCLUDE_DIRS="$FX/repo/scripts" JOBS=2 MIN_COVERAGE_PCT="$2" \
    bash "$RUNNER" >"$FX/$1.log" 2>&1 || COV_RC=$?
}

# hits <line>: the lcov hit count for that line of the fixture script.
hits() { sed -n "s/^DA:$1,//p" "$FX/cov/lcov.info"; }

run_cov cov 0

test_start "run_coverage_writes_lcov"
assert_equals "0|SF:$FX/repo/scripts/lib.sh" "$COV_RC|$(grep '^SF:' "$FX/cov/lcov.info")" \
  "the runner succeeds and reports the fixture script"

test_start "run_coverage_counts_command_substitution"
assert_true '[[ "$(hits 4)" -ge 2 ]]' "a line run inside \$(...) is counted twice: the assignment and the nested command"

test_start "run_coverage_traces_regression_tests"
assert_true '[[ "$(hits 8)" -ge 1 ]]' "a subshell line that only regression/test_lib.sh reaches is counted"

test_start "run_coverage_keeps_same_named_tests_apart"
assert_true '[[ "$(hits 3)" -ge 1 && "$(hits 8)" -ge 1 ]]' \
  "unit/test_lib.sh and regression/test_lib.sh both contribute their lines"

test_start "run_coverage_reports_uncovered_lines"
assert_true '[[ "$(hits 11)" == 0 ]] && grep -q "4/5 lines = 80.00%" "$FX/cov.log"' \
  "an uncalled function's line is reported as 0 and the total is 4/5"

test_start "run_coverage_enforces_minimum"
run_cov cov-floor 90
assert_true '[[ $COV_RC -ne 0 ]] && grep -q "coverage 80.00% is below the floor 90%" "$FX/cov-floor.log"' \
  "coverage below MIN_COVERAGE_PCT fails the run and says so"

test_start "run_coverage_passes_at_minimum"
run_cov cov-met 80
assert_equals "0" "$COV_RC" "coverage at MIN_COVERAGE_PCT passes"

test_start "run_coverage_names_skipped_tests_only_when_there_are_some"
assert_equals "no" "$(grep -q 'skipped-by-policy' "$FX/cov.log" && echo yes || echo no)" \
  "no skip list, no skipped-by-policy line"

# run_tree <name> [VAR=value...]: the runner on $FX/<name> (a tests/ tree
# built by the caller), reporting on the fixture script.
run_tree() {
  local name="$1"
  shift
  COV_RC=0
  env REPO_ROOT="$FX/repo" TESTS_DIR="$FX/$name" COVERAGE_DIR="$FX/$name-cov" \
    COV_INCLUDE_DIRS="$FX/repo/scripts" JOBS=1 MIN_COVERAGE_PCT=0 "$@" \
    bash "$RUNNER" >"$FX/$name.log" 2>&1 || COV_RC=$?
}

test_start "run_coverage_without_tests_fails"
mkdir -p "$FX/empty/unit" "$FX/empty/regression"
run_tree empty
assert_equals "1:yes" "$COV_RC:$(grep -q 'no unit or regression test files discovered' "$FX/empty.log" && echo yes)" \
  "nothing to trace is an error"

test_start "run_coverage_lists_at_most_ten_missing_results"
# The first test kills its xargs worker; with JOBS=1 xargs then stops, and
# the twelve tests after it never record a result.
mkdir -p "$FX/partial/unit" "$FX/partial/regression"
printf '#!/usr/bin/env bash\nkill -TERM $PPID\n' >"$FX/partial/unit/test_00_killer.sh"
for i in 01 02 03 04 05 06 07 08 09 10 11 12; do
  printf '#!/usr/bin/env bash\necho "RESULTS:1:1:0"\n' >"$FX/partial/unit/test_${i}.sh"
done
run_tree partial COV_TIMEOUT_CMD=
assert_equals "5:10:yes" \
  "$COV_RC:$(grep -c '::error::no result recorded for:' "$FX/partial.log"):$(grep -q '… and [0-9]* more' "$FX/partial.log" && echo yes)" \
  "ten missing tests are named, the rest summarised, and the run is invalid"

test_start "run_coverage_empty_report_fails"
# A test tree that runs fine but touches nothing under an include dir that
# holds no scripts: the aggregator writes an empty lcov.info.
mkdir -p "$FX/noscripts/unit" "$FX/noscripts/regression" "$FX/empty-include"
printf '#!/usr/bin/env bash\necho "RESULTS:1:1:0"\n' >"$FX/noscripts/unit/test_x.sh"
run_tree noscripts COV_INCLUDE_DIRS="$FX/empty-include"
assert_equals "1:yes" "$COV_RC:$(grep -q 'failed to produce lcov.info' "$FX/noscripts.log" && echo yes)" \
  "an empty report is an error, not 0%"

test_start "run_coverage_truncated_records_invalidate_the_run"
# A test whose trace carries a record for a measured file that lost its
# terminator (as bash 3.2 does to a long PS4): the aggregator fails with 4.
mkdir -p "$FX/cut/unit" "$FX/cut/regression"
printf '#!/usr/bin/env bash\nsource "%s/repo/scripts/lib.sh"\nsubst_line >/dev/null\necho "+@COV@:3:%s/repo/scripts/li" >&2\necho "RESULTS:1:1:0"\n' \
  "$FX" "$FX" >"$FX/cut/unit/test_cut.sh"
run_tree cut
assert_equals "4:yes" "$COV_RC:$(grep -q 'trace records for measured files were truncated' "$FX/cut.log" && echo yes)" \
  "the runner exits with the aggregator's status"

test_start "run_coverage_prints_its_record_format"
rc=0
out="$(bash "$RUNNER" --print-ps4 2>&1)" || rc=$?
assert_equals "0" "$rc" "--print-ps4 exits 0"
printf 'echo traced\n' >"$FX/traced.sh"
assert_equals "+@COV@:1:traced.sh:@ echo traced" \
  "$(env -u BASH_ENV -u BASH_XTRACEFD COV_ROOT="$FX" PS4="$out" bash -x "$FX/traced.sh" 2>&1 >/dev/null)" \
  "as PS4 it records the line and the path from COV_ROOT"

# What stops a test that hangs: timeout, gtimeout (Homebrew) or perl. The
# stubs record the call and run the test; one test tree serves them all.
mkdir -p "$FX/one/unit" "$FX/one/regression" "$FX/stubs"
sed "s|\$(dirname \"\$0\")/../..|$FX/repo|" "$FX/repo/tests/unit/test_lib.sh" >"$FX/one/unit/test_lib.sh"
BARE="$(path_without "$FX/bare" timeout gtimeout)"

test_start "run_coverage_uses_the_timeout_there_is"
for tool in timeout gtimeout; do
  mkdir -p "$FX/stubs/$tool"
  printf '#!/bin/sh\necho "$0 $1 $2" >>"%s"\nshift 2\nexec "$@"\n' "$FX/$tool.calls" >"$FX/stubs/$tool/$tool"
  chmod +x "$FX/stubs/$tool/$tool"
  run_tree one PATH="$FX/stubs/$tool:$BARE" COV_TEST_TIMEOUT=77
  assert_equals "0|$FX/stubs/$tool/$tool --kill-after=5 77" "$COV_RC|$(cat "$FX/$tool.calls" 2>/dev/null)" "$tool runs the test"
done
run_tree one PATH="$BARE" COV_TEST_TIMEOUT=77
assert_equals "0" "$COV_RC" "perl does where there is neither"
assert_equals "0" "$(cut -f1 "$FX/one-cov/status/unit__test_lib.sh.status")" "and passes on the test's status"
assert_true 'grep -q "3/5 lines = 60.00%" "$FX/one.log"' "its lines are counted"

# What a sweep starts for each test. Run by hand it needs the settings the
# sweep exports.
test_start "run_coverage_traces_one_test"
mkdir -p "$FX/w/trace" "$FX/w/status" "$FX/w/tests/unit"
printf 'printf "%%s|" "$PS4" "$BASH_ENV" "${COV_TRACE_FILE##*/}" >"%s"\necho to-stderr >&2\nexit 7\n' "$FX/w/seen" \
  >"$FX/w/tests/unit/test_x.sh"
: >"$FX/w/env.sh"
rc=0
out="$(COV_TRACE_DIR="$FX/w/trace" COV_STATUS_DIR="$FX/w/status" COV_BASH_ENV="$FX/w/env.sh" COV_TESTS_DIR="$FX/w/tests" \
  COV_TEST_TIMEOUT=5 COV_TIMEOUT_CMD='' TESTS_DIR="$FX/w/tests" COVERAGE_DIR="$FX/w/cov" bash "$RUNNER" --run-one "$FX/w/tests/unit/test_x.sh" 2>&1)" || rc=$?
assert_equals "0|" "$rc|$out" "the worker succeeds and is silent: the test's status is data"
assert_equals "7|unit/test_x.sh" "$(cut -f1,3 "$FX/w/status/unit__test_x.sh.status" 2>/dev/null | tr '\t' '|')" "the status names the test"
assert_equals "to-stderr" "$(cat "$FX/w/trace/unit__test_x.sh.trace" 2>/dev/null)" "stderr goes to the trace"
assert_equals "$(bash "$RUNNER" --print-ps4)|$FX/w/env.sh|unit__test_x.sh.trace|" "$(cat "$FX/w/seen" 2>/dev/null)" "and the test is traced"

test_start "run_coverage_names_a_test_that_hangs"
mkdir -p "$FX/hang/unit" "$FX/hang/regression"
printf '#!/usr/bin/env bash\nexec sleep 20\n' >"$FX/hang/unit/test_hang.sh"
printf '#!/bin/sh\nsleep 1\nexit 124\n' >"$FX/stubs/timeout/timeout"
run_tree hang PATH="$FX/stubs/timeout:$BARE" COV_TEST_TIMEOUT=1
assert_equals "3:yes" "$COV_RC:$(grep -q '::error::killed by coverage timeout: unit/test_hang.sh (' "$FX/hang.log" && echo yes)" \
  "a killed test makes the run invalid"

test_start "run_coverage_names_a_test_it_was_told_to_skip"
run_tree one COV_SKIP_TESTS=unit/test_lib.sh
assert_equals "1:yes" "$COV_RC:$(grep -q 'no unit or regression test files discovered' "$FX/one.log" && echo yes)" \
  "with every test skipped nothing is left"

# A bash whose records are missing or cut (as bash 3.2 cuts a long PS4)
# stops the run before any test: its number would be wrong.
REAL_BASH="$(command -v bash)"
mkdir -p "$FX/stubs/bash"
# bad_bash BODY: a tree run where the bash on PATH is BODY; -c still works.
bad_bash() {
  printf '#!/bin/sh\n[ "$1" != -c ] || exec "%s" "$@"\n%s\n' "$REAL_BASH" "$1" >"$FX/stubs/bash/bash"
  chmod +x "$FX/stubs/bash/bash"
  COV_RC=0
  env REPO_ROOT="$FX/repo" TESTS_DIR="$FX/one" COVERAGE_DIR="$FX/bad-cov" COV_INCLUDE_DIRS="$FX/repo/scripts" \
    PATH="$FX/stubs/bash:$PATH" "$REAL_BASH" "$RUNNER" >"$FX/bad.log" 2>&1 || COV_RC=$?
}
test_start "run_coverage_refuses_a_bash_it_cannot_measure"
bad_bash 'exit 0'
assert_equals "2:yes" "$COV_RC:$(grep -q 'xtrace probe captured no usable records via bash' "$FX/bad.log" && echo yes)" \
  "no records at all"
bad_bash 'echo "+@COV@:3:x.sh:@ echo" >&2; echo "+@COV@:4:a/very/long/pa" >&2'
assert_equals "2:yes" "$COV_RC:$(grep -q 'truncates the PS4 expansion' "$FX/bad.log" && echo yes)" "records that are cut"
assert_true 'grep -q "Use a shorter checkout path" "$FX/bad.log"' "and what to do about it"
assert_true '[[ ! -e "$FX/bad-cov/lcov.info" ]]' "no report is written"

# --- tests/framework/trace_env.sh: a copy, and an interactive bash -------------
mkdir -p "$FX/deploy/tests" "$FX/deploy/src"
printf 'greet() {\n  local who="$1"\n  echo "hello $who"\n}\nif [[ $- == *i* ]]; then\n  echo ready\nfi\n' >"$FX/deploy/src/rc.sh"
cat >"$FX/deploy/tests/test_rc.sh" <<EOF
source "$REPO_ROOT/tests/framework/trace_env.sh"
work="\$(mktemp -d "$FX/w.XXXXXX")"
trace_copy "$FX/deploy/src/rc.sh" "\$work"
trace_rc "\$work/rc" "\$work/rc.sh"
trace_code "\$work/code" "greet you"
env -i "\${TRACE_ENV[@]}" PATH="\$PATH" bash --noprofile --rcfile "\$work/rc" -i -c ". '\$work/code'"
printf 'greet typed\nexit\n' | env -i "\${TRACE_ENV[@]}" PATH="\$PATH" bash --noprofile --rcfile "\$work/rc" -i
EOF
test_start "a_copy_run_by_an_interactive_bash_counts_for_its_file"
if bash -c '((BASH_VERSINFO[0] < 4))'; then
  test_skip "bash 3.2 numbers the lines of a function from its start here"
  print_summary
  exit 0
fi
env REPO_ROOT="$FX/deploy" TESTS_DIR="$FX/deploy/tests" COVERAGE_DIR="$FX/deploy-cov" COV_INCLUDE_DIRS="$FX/deploy/src" \
  JOBS=1 MIN_COVERAGE_PCT=100 bash "$RUNNER" "$FX/deploy/tests/test_rc.sh" >"$FX/deploy.log" 2>&1
assert_equals "0" "$?" "every line of the original is counted as run"
# The function ran twice: from the code file, and typed at the prompt, where
# bash would number its first line 2 whatever the file, so that one is not traced.
assert_equals "DA:2,1 DA:3,1" "$(grep -E '^DA:[23],' "$FX/deploy-cov/lcov.info" | tr '\n' ' ' | sed 's/ $//')" "at its own line, once"

print_summary
