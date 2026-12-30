#!/usr/bin/env bash
# Copyright (c) 2015-2026 Sebastien Rousseau
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Unit tests for benches/benchmark_runner.sh (zero-match failure and happy path).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/trace_env.sh"

RUNNER="$REPO_ROOT/benches/benchmark_runner.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Extract function definitions from benches/benchmark_runner.sh without running main.
FUNCS="$WORK/funcs.sh"
awk '/^main\(\)/ { exit } { print }' "$RUNNER" >"$FUNCS"
trace_as "$FUNCS" "$RUNNER"

test_start "benchmark_function_sourcing_fails_when_zero_functions"
empty_root="$WORK/empty"
mkdir -p "$empty_root/defaults/.chezmoitemplates/functions"
rc=0
out="$(
  bash -c "
    source '$FUNCS'
    REPO_ROOT='$empty_root'
    benchmark_function_sourcing
  " 2>&1
)" || rc=$?
assert_equals 1 "$rc" "zero function files exits 1"
assert_contains "No function files found" "$out" "reports missing function files"

test_start "benchmark_function_sourcing_counts_real_functions"
full_root="$WORK/full"
mkdir -p "$full_root/defaults/.chezmoitemplates/functions"/{one,two}
printf 'dummy_fn() { :; }\n' >"$full_root/defaults/.chezmoitemplates/functions/one/a.sh"
printf 'dummy_fn2() { :; }\n' >"$full_root/defaults/.chezmoitemplates/functions/two/b.sh"
out="$(
  bash -c "
    source '$FUNCS'
    REPO_ROOT='$full_root'
    benchmark_function_sourcing
  " 2>&1
)"
assert_equals 0 $? "real function files pass"
assert_contains "All 2 functions load" "$out" "reports exact function count 2"

test_start "benchmark_memory_usage_fails_when_zero_functions"
rc=0
out="$(
  bash -c "
    ps() { echo 1024; }
    source '$FUNCS'
    REPO_ROOT='$empty_root'
    benchmark_memory_usage
  " 2>&1
)" || rc=$?
assert_equals 1 "$rc" "memory benchmark with zero functions exits 1"
assert_contains "no function files loaded" "$out" "reports zero functions loaded"

test_start "benchmark_memory_usage_runs_with_real_functions"
out="$(
  bash -c "
    ps() { echo 1024; }
    source '$FUNCS'
    store_result() { :; }
    REPO_ROOT='$full_root'
    benchmark_memory_usage
  " 2>&1
)"
assert_equals 0 $? "memory benchmark succeeds with real functions"
assert_contains "Memory usage" "$out" "prints memory usage result"

# A stub shell: its first start takes FIRST seconds, as one that builds its
# caches does, and later ones REST.
bench_shell() {
  rm -rf "$WORK/shell"
  mkdir -p "$WORK/shell"
  printf '#!/bin/sh\n[ -e "%s" ] && exec sleep %s\n: >"%s"\nexec sleep %s\n' \
    "$WORK/shell/started" "$2" "$WORK/shell/started" "$1" >"$WORK/shell/stubsh"
  chmod +x "$WORK/shell/stubsh"
  PATH="$WORK/shell:$PATH" bash -c "
    source '$FUNCS'
    store_result() { :; }
    benchmark_single_shell stubsh stubsh 300
    echo \"failures=\$BENCH_FAILURES\"
  " 2>&1
}

test_start "benchmark_leaves_out_the_first_start"
rc=0
out="$(bench_shell 3 0)" || rc=$?
assert_equals 0 "$rc" "the benchmark runs"
assert_contains "PASS" "$out" "a shell that is only slow the first time passes"

test_start "benchmark_fails_a_slow_shell_and_carries_on"
rc=0
out="$(bench_shell 0.5 0.5)" || rc=$?
assert_equals 0 "$rc" "a failure does not stop the remaining benchmarks"
assert_contains "exceeds 300ms" "$out" "a shell that is always slow fails"
assert_contains "failures=1" "$out" "and is counted"

# ps reports 1 MB before the functions load and 100 MB after.
test_start "benchmark_counts_too_much_memory"
out="$(
  bash -c "
    ps() { if [[ -e '$WORK/measured' ]]; then echo 102400; else : >'$WORK/measured'; echo 1024; fi; }
    source '$FUNCS'
    store_result() { :; }
    REPO_ROOT='$full_root'
    benchmark_memory_usage
    echo \"failures=\$BENCH_FAILURES\"
  " 2>&1
)"
assert_contains "exceeds 50MB" "$out" "99 MB of functions fails"
assert_contains "failures=1" "$out" "and is counted"

test_start "benchmark_counts_a_regression"
printf '{"metric": "zsh_startup", "value": 100}\n' >"$WORK/baseline.json"
printf '{"metric": "zsh_startup", "value": 150}\n' >"$WORK/results.json"
out="$(
  bash -c "
    source '$FUNCS'
    BASELINE_FILE='$WORK/baseline.json'
    RESULTS_FILE='$WORK/results.json'
    check_regression
    echo \"failures=\$BENCH_FAILURES\"
  " 2>&1
)"
assert_contains "increased 50%" "$out" "a start 50% slower than the baseline is a regression"
assert_contains "failures=1" "$out" "and is counted"

# The whole run on this repository: the function files moved into folders of
# their own, and the weekly run found none and failed before the comparison.
SHELLS="$WORK/shells"
mkdir -p "$SHELLS"
for tool in awk basename bash cat cp cut dirname grep mkdir ps tail tr; do ln -s "$(type -P "$tool")" "$SHELLS/$tool"; done
for tool in zsh fish nu; do
  printf '#!/bin/sh\necho "${0##*/} $*" >>"%s/starts"\n' "$WORK" >"$SHELLS/$tool"
  chmod +x "${SHELLS:?}/$tool"
done
# Without perl the clock is `date +%s`. This one goes STEP seconds on each time
# it is read, so what a run measures does not depend on the computer.
cat >"$SHELLS/date" <<EOF
#!/bin/sh
[ "\$1" = +%s ] || exec "$(type -P date)" "\$@"
read -r now <"$WORK/clock"
echo "\$((now + STEP))" | tee "$WORK/clock"
EOF
chmod +x "${SHELLS:?}/date"
ln -s "$(type -P tee)" "$SHELLS/tee"
echo 1000 >"$WORK/clock"
# benchmark NAME=VALUE...: one run, on that clock.
benchmark() {
  rc=0
  out="$(env -i "${TRACE_ENV[@]}" PATH="$SHELLS" HOME="$WORK/home" RESULTS_DIR="$WORK/results" STEP=0 "$@" "$BASH" "$RUNNER" 2>&1)" || rc=$?
}

test_start "benchmark_run_measures_everything"
mkdir -p "$WORK/home"
benchmark
assert_equals 0 "$rc" "the run passes: $out"
assert_equals "bash_startup zsh_startup fish_startup nushell_startup memory_usage_kb" \
  "$(sed 's/.*"metric": "\([a-z_]*\)".*/\1/' "$WORK"/results/benchmark_*.json | tr '\n' ' ' | sed 's/ $//')" "each shell and the memory have a line"
assert_equals "fish -c exit
nu -i -c exit
zsh -i -c exit" "$(LC_ALL=C sort -u "$WORK/starts")" "each shell is started, all but fish as an interactive one"
assert_equals 18 "$(grep -c . "$WORK/starts")" "six times"
assert_contains "Saving current run as baseline" "$out" "the first run is the baseline"
assert_file_exists "$WORK/results/baseline.json" "which is kept"

test_start "benchmark_run_reports_what_changed"
rm "$WORK"/results/benchmark_*.json
sed 's/\("bash_startup", "value": \)[0-9]*/\110000/; s/\("zsh_startup", "value": \)[0-9]*/\1900/; /fish/d' "$WORK/results/baseline.json" >"$WORK/slow" && mv "$WORK/slow" "$WORK/results/baseline.json"
benchmark
assert_equals 0 "$rc" "faster than the baseline passes"
assert_contains "zsh_startup decreased 100%" "$out" "and is said"
assert_not_contains "fish_startup" "$out" "what the baseline does not have is not compared"
rm "$SHELLS/fish"
benchmark STEP=1
assert_equals 1 "$rc" "a shell above its limit fails the run"
assert_contains "zsh startup 1000ms exceeds 500ms" "$out" "with its time"
assert_contains "BENCHMARK FAILED" "$out" "and the run says so"
assert_contains "fish not available" "$out" "a shell that is not there is left out"

test_start "benchmark_warns_of_slow_files"
out="$(
  bash -c "
    source '$FUNCS'
    REPO_ROOT='$full_root'
    measure_time_ms() { echo 201; }
    benchmark_function_sourcing
    echo end
  " 2>&1
)"
assert_contains "a.sh took 201ms" "$out" "the first one"
assert_contains "b.sh took 201ms" "$out" "does not end the run"
assert_not_contains "within threshold" "$out" "and they are not called good"

print_summary
