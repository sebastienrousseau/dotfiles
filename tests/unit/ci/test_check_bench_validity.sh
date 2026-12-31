#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-bench-validity.py (P1.47).
# shellcheck disable=SC1090,SC1091,SC2034,SC2016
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

# case_is <0|1> <what> <line...>: whether a benchmark with those lines passes.
case_is() {
  test_start "bench_$2"
  printf '%s\n' '#!/usr/bin/env bash' "${@:3}" >"$WORK/case.sh"
  python3 "$CHECK" "$WORK/case.sh" >/dev/null 2>&1
  assert_equals "$1" $? "$2: ${*:3}"
}
case_is 1 "discarded_with_true" 'hyperfine --runs 5 "zsh -i" || true'
case_is 1 "discarded_with_colon" 'hyperfine --runs 5 "zsh -i" || :'
case_is 1 "discarded_with_echo" 'ms=$(hyperfine --runs 5 "zsh -i" 2>/dev/null || echo 0)'
case_is 1 "discarded_after_a_redirect" 'hyperfine -N zsh >/dev/null 2>&1 || true; jq . out.json'
case_is 1 "discarded_on_a_later_line" 'hyperfine --runs 5 \' '  --export-json out.json \' '  "zsh -i" || true'
case_is 1 "discarded_after_a_line_break" 'hyperfine --runs 5 "zsh -i" ||' '  true'
case_is 1 "ignored_on_a_later_line" 'hyperfine --runs 5 \' '  --ignore-failure "zsh -i"'
case_is 1 "ignored_with_a_value" 'hyperfine --ignore-failure=all-non-zero "zsh -i"'
case_is 1 "ignored_in_joined_flags" 'hyperfine -Ni "zsh -i"'
case_is 1 "discarded_inside_the_timed_command" 'hyperfine --runs 5 "zsh -i -c exit || true"'
case_is 0 "an_option_of_the_timed_command" 'hyperfine --runs 5 "zsh -i -c exit"'
case_is 0 "a_failure_that_is_handled" 'hyperfine --runs 5 "zsh -i" || exit 2'
case_is 0 "an_unrelated_command_after_it" 'hyperfine --runs 5 "zsh -i"; rm out.json || true'
case_is 0 "a_check_for_the_tool" 'command -v hyperfine || true'

test_start "bench_scan_covers_scripts_and_workflows"
mkdir -p "$WORK/repo/plugins/doctor/libexec" "$WORK/repo/.github/workflows"
printf 'hyperfine -i zsh\n' >"$WORK/repo/plugins/doctor/libexec/benchmark.sh"
printf '        run: |\n          hyperfine -N zsh || true\n' >"$WORK/repo/.github/workflows/nightly.yml"
err="$(python3 "$CHECK" --repo "$WORK/repo" 2>&1)"
assert_contains "benchmark.sh:1: hyperfine with -i" "$err" "the benchmark a user runs"
assert_contains "nightly.yml:2: the failure of hyperfine is thrown away" "$err" "and the workflows"

test_summary
