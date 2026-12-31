#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# `dot doctor` times real interactive shells. An interactive shell takes the
# terminal it finds for itself, and Ctrl-C then goes to it and not to doctor,
# which went on to the end. So the shells are timed without a terminal.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/doctor-latency.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/plugins/doctor/libexec" "$WORK/benches" "$WORK/bin"
printf '#!/bin/sh\n' >"$WORK/bin/hyperfine"
chmod +x "${WORK:?}/bin/hyperfine"
# What doctor.sh gives the function, and the function.
cat >"$WORK/run.sh" <<EOF
SCRIPT_DIR="$WORK/plugins/doctor/libexec" PATH="$WORK/bin:\$PATH"
_toolchain_installing() { return 1; }
resolve_source_dir() { echo "$WORK"; }
_ok() { echo "ok \$*"; }
_warn() { echo "warn \$*"; }
source "$REPO_ROOT/lib/dot/probe.sh"
source "$REPO_ROOT/plugins/doctor/libexec/diagnose/performance.sh"
_doctor_perf_startup_latency
EOF

test_start "shells_are_timed_without_a_terminal"
printf 'if (: </dev/tty) 2>/dev/null; then echo "a terminal"; else echo "no terminal"; fi\n' >"$WORK/benches/bench.sh"
out="$(at_terminal "" bash "$WORK/run.sh")"
assert_contains "no terminal" "$out" "the bench cannot take the terminal"
assert_contains "ok startup latency" "$out" "and its verdict is read"

test_start "a_breach_of_a_threshold_is_a_warning"
printf 'exit 1\n' >"$WORK/benches/bench.sh"
assert_contains "warn startup latency threshold exceeded" "$(bash "$WORK/run.sh")" "status 1 says a shell was slow"

test_start "a_bench_that_measured_nothing_is_no_breach"
printf 'exit 2\n' >"$WORK/benches/bench.sh"
assert_contains "nothing measured" "$(bash "$WORK/run.sh")" "status 2 says there is no reading"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
