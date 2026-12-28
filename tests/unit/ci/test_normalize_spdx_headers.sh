#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/normalize-spdx-headers.sh.
# Exercises --help, bad flags, clean repo, --list, --check, and in-place
# normalization in an isolated temporary git repository.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCRIPT="$REPO_ROOT/tools/ci/normalize-spdx-headers.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/normalize-spdx.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "normalize_spdx_help_and_unknown_flag"
out="$(bash "$SCRIPT" --help)"
assert_equals 0 $? "--help exits 0"
assert_contains "normalize-spdx-headers.sh" "$out" "prints usage"
bash "$SCRIPT" --bogus >/dev/null 2>&1
assert_equals 2 $? "unknown flag exits 2"

test_start "normalize_spdx_list_check_and_rewrite_in_temp_repo"
REPO="$WORK/repo"
mkdir -p "$REPO/fixtures"
git -C "$REPO" init -q
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "Test User"
git -C "$REPO" config commit.gpgsign false
# REUSE-IgnoreStart -- fixture text, not a declaration
printf '# SPDX-License-Identifier: MIT\n' >"$REPO/a.sh"
printf '// SPDX-License-Identifier: MIT OR Apache-2.0\n' >"$REPO/b.go"
printf '# SPDX-License-Identifier: BSD-3-Clause\n' >"$REPO/vendor.sh"
printf '# SPDX-License-Identifier: MIT\n' >"$REPO/fixtures/exact.sh"
# REUSE-IgnoreEnd
git -C "$REPO" add a.sh b.go vendor.sh fixtures/exact.sh
git -C "$REPO" commit -qm "seed"

listed="$(REPO_ROOT="$REPO" bash "$SCRIPT" --list)"
assert_equals 0 $? "--list exits 0"
assert_contains "a.sh" "$listed" "lists a.sh"
assert_contains "b.go" "$listed" "lists b.go"
assert_false "printf '%s' '$listed' | grep -q 'vendor.sh'" "leaves unknown grant alone"
assert_false "printf '%s' '$listed' | grep -q 'fixtures/exact.sh'" "excludes fixtures/"

REPO_ROOT="$REPO" bash "$SCRIPT" --check >/dev/null 2>&1
assert_equals 1 $? "--check fails while stale headers exist"

REPO_ROOT="$REPO" bash "$SCRIPT" >/dev/null 2>&1
assert_equals 0 $? "write mode exits 0"
assert_contains "Apache-2.0 OR MIT" "$(cat "$REPO/a.sh")" "normalizes MIT"
assert_contains "Apache-2.0 OR MIT" "$(cat "$REPO/b.go")" "normalizes reversed grant"
assert_contains "BSD-3-Clause" "$(cat "$REPO/vendor.sh")" "preserves third-party grant"

REPO_ROOT="$REPO" bash "$SCRIPT" --check >/dev/null 2>&1
assert_equals 0 $? "--check passes once normalized"

test_start "normalize_spdx_check_names_forty_files"
# stale FROM TO: tracked files with an old header.
stale() {
  local i
  for ((i = $1; i <= $2; i++)); do
    # REUSE-IgnoreStart -- fixture text, not a declaration
    printf '# SPDX-License-Identifier: MIT\n' >"$REPO/old$i.sh"
    # REUSE-IgnoreEnd
  done
  git -C "$REPO" add -A
}
stale 1 40
out="$(REPO_ROOT="$REPO" bash "$SCRIPT" --check 2>&1)"
assert_equals "40" "$(grep -c '^  old' <<<"$out")" "forty are all named"
assert_not_contains "more" "$out" "with nothing left out"
stale 41 42
out="$(REPO_ROOT="$REPO" bash "$SCRIPT" --check 2>&1)"
assert_equals "40|  ... and 2 more" "$(grep -c '^  old' <<<"$out")|$(tail -n 1 <<<"$out")" "of more, the rest is counted"

test_summary
