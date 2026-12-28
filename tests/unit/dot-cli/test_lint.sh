#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# The flags `dot config check` passes to its tools, and that dot routes to it.
# test_lint_behaviour.sh runs its modes.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/mocks.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

LINT_FILE="$REPO_ROOT/plugins/config/libexec/lint.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

# Stub shellcheck/shfmt record their argv, so the flags the command really
# passes are checked rather than the text of lint.sh.
LINT_TMP="$DOTFILES_COV_TMPDIR/lint-flags"
mkdir -p "$LINT_TMP/bin"
for tool in shellcheck shfmt; do
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"%s/%s.args"\n' "$LINT_TMP" "$tool" >"$LINT_TMP/bin/$tool"
  chmod +x "$LINT_TMP/bin/$tool"
done
PATH="$LINT_TMP/bin:$PATH" bash "$LINT_FILE" --check >/dev/null 2>&1 || true

test_start "lint_cmd_uses_project_shellcheck_flags"
assert_contains "-f gcc --severity=error -e SC1091 -e SC2030 -e SC2031 " "$(head -n 1 "$LINT_TMP/shellcheck.args" 2>/dev/null)" "shellcheck gets the CI flags"

test_start "lint_cmd_uses_project_shfmt_flags"
assert_contains "-i 2 -ci -l " "$(head -n 1 "$LINT_TMP/shfmt.args" 2>/dev/null)" "shfmt gets -i 2 -ci"

# Test: lint is registered in dot CLI dispatch: its help topic resolves.
test_start "lint_cmd_registered_in_dispatch"
if NO_COLOR=1 HOME="$(mktemp -d)" bash "$REPO_ROOT/bin/dot" help config check 2>/dev/null | grep -q 'dot config check'; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: lint registered in dot CLI dispatch"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: lint should be registered in dot CLI dispatch"
fi

echo ""
echo "Lint command tests completed."

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
