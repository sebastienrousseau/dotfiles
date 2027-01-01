#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/perf-ab.py (P1.47 / F54 / F70).
# Verifies that a 1.7x uniform slow-runner slowdown passes, a seeded
# +25% / +20ms regression fails, and a crashing command fails loudly.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

TOOL="$REPO_ROOT/tools/ci/perf-ab.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/perf-ab.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "uniform_slow_runner_passes"
# Both base and head scaled 1.7x (runner variance on unchanged code).
printf '{"samples_ms":[98,101,100,102,99,103,100,101,99,102]}\n' >"$WORK/base.json"
printf '{"samples_ms":[99,102,101,100,103,100,102,101,98,101]}\n' >"$WORK/head.json"
out="$(python3 "$TOOL" compare "$WORK/base.json" "$WORK/head.json")"
assert_equals 0 $? "uniform 1.7x slowdown passes A/B gate"
assert_contains '"regressed": false' "$out" "reports regressed=false"

test_start "seeded_regression_fails"
# Base ~60ms, Head ~85ms (+41%, +25ms, non-overlapping 95% CIs).
printf '{"samples_ms":[58,60,61,59,60,62,59,60,61,60]}\n' >"$WORK/rbase.json"
printf '{"samples_ms":[83,85,86,84,85,87,84,85,86,85]}\n' >"$WORK/rhead.json"
out="$(python3 "$TOOL" compare "$WORK/rbase.json" "$WORK/rhead.json")"
assert_equals 1 $? "seeded +41%/+25ms regression fails A/B gate"
assert_contains '"regressed": true' "$out" "reports regressed=true"

# A busy runner once put more than 10 ms between two runs of `true`. Which
# difference counts is tested above; these two are about the live run.
test_start "live_interleaved_run_passes_identical_commands"
out="$(python3 "$TOOL" run --base-cmd "true" --head-cmd "true" --iters 6 --min-delta-ms 1000 2>&1)"
assert_equals 0 $? "identical live commands pass interleaved run"
assert_contains '"regressed": false' "$out" "reports regressed=false"

test_start "live_interleaved_run_fails_a_slower_head"
out="$(python3 "$TOOL" run --base-cmd "true" --head-cmd "sleep 0.5" --iters 4 --min-delta-ms 100 2>&1)"
assert_equals 1 $? "a head that is half a second slower fails"
assert_contains '"regressed": true' "$out" "reports regressed=true"

test_start "crashing_command_fails_loudly"
python3 "$TOOL" run --base-cmd "true" --head-cmd "exit 2" --iters 4 >/dev/null 2>&1
assert_not_equals 0 $? "crashing command is never swallowed"

test_summary
