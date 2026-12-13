#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/diff-cli-transcripts.py (P1.28 / F4).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

TOOL="$REPO_ROOT/tools/ci/diff-cli-transcripts.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cli-diff-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "record_and_compare_identical_transcripts_pass"
python3 "$TOOL" record --os linux --repo "$REPO_ROOT" --out "$WORK/linux.json" >/dev/null
assert_equals 0 $? "records linux transcript"
python3 "$TOOL" record --os darwin --repo "$REPO_ROOT" --out "$WORK/darwin.json" >/dev/null
assert_equals 0 $? "records darwin transcript"
python3 "$TOOL" compare "$WORK/linux.json" "$WORK/darwin.json" >/dev/null
assert_equals 0 $? "identical transcripts pass differential comparison"

test_start "exit_code_mismatch_between_platforms_fails"
sed 's/"rc": 127/"rc": 1/' "$WORK/darwin.json" >"$WORK/bad.json"
err="$(python3 "$TOOL" compare "$WORK/linux.json" "$WORK/bad.json" 2>&1)"
rc=$?
assert_equals 1 "$rc" "exit-code difference fails differential check"
assert_contains "unknown_cmd" "$err" "names the diverging case"

test_summary
