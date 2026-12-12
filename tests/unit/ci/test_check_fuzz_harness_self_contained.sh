#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-fuzz-harness-self-contained.sh.
# Uses a stub `go` binary so tests run fast and hermetically without compiling.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCRIPT="$REPO_ROOT/tools/ci/check-fuzz-harness-self-contained.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/fuzz-self-contained.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "fuzz_harness_missing_dir_exits_2"
bash "$SCRIPT" "$WORK/does-not-exist" >/dev/null 2>&1
assert_equals 2 $? "missing directory exits 2"

test_start "fuzz_harness_missing_go_exits_2"
mkdir -p "$WORK/empty-fuzz" "$WORK/no-go-bin"
ln -s "$(command -v bash)" "$WORK/no-go-bin/bash"
PATH="$WORK/no-go-bin" "$WORK/no-go-bin/bash" "$SCRIPT" "$WORK/empty-fuzz" >/dev/null 2>&1
assert_equals 2 $? "missing go exits 2"

test_start "fuzz_harness_no_harnesses_exits_2"
mkdir -p "$WORK/mock-bin"
cat >"$WORK/mock-bin/go" <<'EOF'
#!/usr/bin/env bash
exit "${FAKE_GO_VET_RC:-0}"
EOF
chmod +x "$WORK/mock-bin/go"
PATH="$WORK/mock-bin:$PATH" bash "$SCRIPT" "$WORK/empty-fuzz" >/dev/null 2>&1
assert_equals 2 $? "directory with no fuzz harnesses exits 2"

test_start "fuzz_harness_passes_and_fails_with_shared_files"
FUZZ="$WORK/fuzz"
mkdir -p "$FUZZ"
printf 'module example.com/fuzz\n\ngo 1.24\n' >"$FUZZ/go.mod"
printf 'package fuzz\n\nfunc shared() {}\n' >"$FUZZ/shared.go"
printf 'package fuzz\n\nimport "testing"\n\nfunc FuzzAlpha(f *testing.F) { shared() }\n' >"$FUZZ/alpha_test.go"

out="$(PATH="$WORK/mock-bin:$PATH" FAKE_GO_VET_RC=0 bash "$SCRIPT" "$FUZZ" 2>&1)"
assert_equals 0 $? "passes when go vet succeeds"
assert_contains "ok   alpha_test.go" "$out" "reports passing harness"

out="$(PATH="$WORK/mock-bin:$PATH" FAKE_GO_VET_RC=1 bash "$SCRIPT" "$FUZZ" 2>&1)"
assert_equals 1 $? "fails when go vet fails"
assert_contains "not self-contained" "$out" "reports non-self-contained harness"

test_summary
