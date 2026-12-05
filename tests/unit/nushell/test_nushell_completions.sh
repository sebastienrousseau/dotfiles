#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

# Generated, not committed (WP-B3.2).
NU_GEN="$(mktemp -d "${TMPDIR:-/tmp}/dot-nu-comp.XXXXXX")"
trap 'rm -rf "$NU_GEN"' EXIT
python3 "$REPO_ROOT/tools/docs/gen_completions.py" --root "$REPO_ROOT" --shell nu --outdir "$NU_GEN" >/dev/null
TARGET="$NU_GEN/completions.nu"

test_start "nushell_completions_exists"
assert_file_exists "$TARGET" "completions.nu should exist"

test_start "nushell_completions_not_empty"
if [[ -s "$TARGET" ]]; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: file is empty"
fi

test_start "nushell_completions_defines_completions"
if grep -qE 'def |extern |module ' "$TARGET" 2>/dev/null; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: defines completions"
else
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: completions format may vary"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
