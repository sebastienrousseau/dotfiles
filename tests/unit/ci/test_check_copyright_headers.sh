#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural except tools/ci/check-copyright-headers.sh
# shellcheck disable=SC1090,SC1091,SC2034
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

SCRIPT_FILE="$REPO_ROOT/tools/ci/check-copyright-headers.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "script_exists"
assert_file_exists "$SCRIPT_FILE" "check-copyright-headers.sh must exist"

test_start "script_is_executable"
if [[ -x "$SCRIPT_FILE" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: script must be executable"
fi

test_start "script_valid_syntax"
if bash -n "$SCRIPT_FILE" 2>/dev/null; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: invalid bash syntax"
fi

test_start "uses_set_euo_pipefail"
assert_file_contains "$SCRIPT_FILE" "set -euo pipefail" "must use strict mode"

test_start "accepts_extensions_flag"
assert_file_contains "$SCRIPT_FILE" -- "--extensions=" "must accept --extensions=<list>"

test_start "accepts_excludes_flag"
assert_file_contains "$SCRIPT_FILE" -- "--excludes=" "must accept --excludes=<regex>"

test_start "narrow_patterns_drop_bare_c_parens"
# The bare "(c) " pattern is intentionally NOT in the list — it matches
# ordinary C-language comments. Verify it isn't present as a standalone
# array entry (a line that is just whitespace + "(c) " + end-of-line).
if grep -qE '^[[:space:]]+"\(c\) "$' "$SCRIPT_FILE"; then
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: '(c) ' must not be a standalone pattern"
else
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
fi

test_start "matches_copyright_paren_c"
assert_file_contains "$SCRIPT_FILE" "Copyright (c)" "must match Copyright (c) pattern"

test_start "matches_spdx"
# REUSE-IgnoreStart -- assertion string, not a declaration
assert_file_contains "$SCRIPT_FILE" "SPDX-License-Identifier:" "must match SPDX header"
# REUSE-IgnoreEnd

# ---------------------------------------------------------------------------
# End-to-end: run the script in a temp dir with a known-good and known-bad file
# ---------------------------------------------------------------------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"; cov_teardown_sandbox' EXIT

# File WITH a valid header
# REUSE-IgnoreStart -- fixture text, not a declaration
cat >"$TMP/good.sh" <<'EOF'
#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2026 Sebastien Rousseau
echo hi
EOF
# REUSE-IgnoreEnd

# File WITHOUT any recognised header
cat >"$TMP/bad.sh" <<'EOF'
#!/usr/bin/env bash
echo nope
EOF

test_start "passes_on_clean_tree"
pushd "$TMP" >/dev/null
if command -v rg >/dev/null 2>&1; then
  # Remove bad file for the "clean" run
  rm -f "$TMP/bad.sh"
  if bash "$SCRIPT_FILE" --extensions=sh >/dev/null 2>&1; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: expected exit 0 on clean tree"
  fi
else
  printf '%b\n' "  ${YELLOW}∼${NC} $CURRENT_TEST: skipped (ripgrep unavailable)"
fi
popd >/dev/null

test_start "fails_on_missing_header"
pushd "$TMP" >/dev/null
if command -v rg >/dev/null 2>&1; then
  # Restore bad file
  cat >"$TMP/bad.sh" <<'EOF'
#!/usr/bin/env bash
echo nope
EOF
  set +e
  bash "$SCRIPT_FILE" --extensions=sh >/dev/null 2>&1
  ec=$?
  set -e
  if [[ "$ec" -eq 1 ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: expected exit 1, got $ec"
  fi
else
  printf '%b\n' "  ${YELLOW}∼${NC} $CURRENT_TEST: skipped (ripgrep unavailable)"
fi
popd >/dev/null

# A copyright line that reserves all rights contradicts the open grant,
# even in a file whose extension the header scan does not cover.
test_start "fails_on_all_rights_reserved"
pushd "$TMP" >/dev/null
if command -v rg >/dev/null 2>&1; then
  rm -f "$TMP/bad.sh"
  mkdir -p "$TMP/.templates"
  cat >"$TMP/.templates/reserved.sh.tmpl" <<'EOF'
# Copyright (c) 2026 Dotfiles. All rights reserved.
echo reserved
EOF
  # A developer's global gitignore hides the directory, as one hid bin/ and
  # let a header through locally that CI then rejected: the check must not
  # depend on whose machine it runs on.
  # rg reads the global ignore from $XDG_CONFIG_HOME/git/ignore once
  # $HOME/.gitconfig names no other excludesFile.
  mkdir -p "$TMP/.git" # rg applies a global ignore only inside a repository
  mkdir -p "$TMP/xdg/git"
  printf '/.templates/\n' >"$TMP/xdg/git/ignore"
  set +e
  # stdin is a pipe, as in CI: rg with no path would search stdin instead.
  out="$(echo unrelated | HOME="$TMP" XDG_CONFIG_HOME="$TMP/xdg" bash "$SCRIPT_FILE" --extensions=sh 2>&1)"
  ec=$?
  set -e
  assert_equals "1" "$ec" "a reserved-rights header fails the check"
  assert_contains ".templates/reserved.sh.tmpl" "$out" "the file is named, despite a global ignore"
  rm -rf "$TMP/.templates" "$TMP/.git" "$TMP/xdg"
else
  printf '%b\n' "  ${YELLOW}∼${NC} $CURRENT_TEST: skipped (ripgrep unavailable)"
fi
popd >/dev/null

# run_in_fixture FILE-CONTENT ARGS...: run the checker over a fresh tree
# holding one file, x.sh, with that content; sets ec and out.
run_in_fixture() {
  local dir content="$1"
  shift
  dir="$(mktemp -d)"
  printf '%b' "$content" >"$dir/x.sh"
  set +e
  out="$(cd "$dir" && echo unrelated | bash "$SCRIPT_FILE" --extensions=sh "$@" 2>&1)"
  ec=$?
  set -e
  rm -rf "$dir"
}

# REUSE-IgnoreStart -- fixture headers, not declarations
test_start "fails_on_narrower_grant"
if command -v rg >/dev/null 2>&1; then
  run_in_fixture '#!/bin/sh\n# SPDX-License-Identifier: MIT\necho hi\n'
  assert_equals "1" "$ec" "a file declaring MIT alone fails under an Apache-2.0 OR MIT grant"
  assert_contains "x.sh: declares 'MIT'" "$out" "the narrower grant is named"
else
  printf '%b\n' "  ${YELLOW}∼${NC} $CURRENT_TEST: skipped (ripgrep unavailable)"
fi

test_start "no_spdx_value_skips_the_grant"
if command -v rg >/dev/null 2>&1; then
  run_in_fixture '#!/bin/sh\n# SPDX-License-Identifier: MIT\necho hi\n' --no-spdx-value
  assert_equals "0" "$ec" "--no-spdx-value checks only that a header exists"
else
  printf '%b\n' "  ${YELLOW}∼${NC} $CURRENT_TEST: skipped (ripgrep unavailable)"
fi
# REUSE-IgnoreEnd

test_start "reserved_rights_on_line_ten_counts"
if command -v rg >/dev/null 2>&1; then
  run_in_fixture '#!/bin/sh\n# Copyright (c) 2026 A\n\n\n\n\n\n\n\n# Copyright (c) 2026 B. All rights reserved.\n'
  assert_equals "1" "$ec" "a reserved-rights line on line 10 is inside the header"
else
  printf '%b\n' "  ${YELLOW}∼${NC} $CURRENT_TEST: skipped (ripgrep unavailable)"
fi

test_start "usage"
rc=0
out="$(bash "$SCRIPT_FILE" --help 2>&1)" || rc=$?
assert_equals "0" "$rc" "--help exits 0"
assert_contains "Copyright header validator" "$out" "and says what it checks"
assert_contains "check-copyright-headers.sh [--extensions=" "$out" "how to call it"
assert_contains "2  invalid invocation" "$out" "and its exit codes, to the last"
assert_not_contains "set -euo" "$out" "and no code"
rc=0
out="$(bash "$SCRIPT_FILE" --bogus 2>&1)" || rc=$?
assert_equals "2" "$rc" "an unknown argument exits 2"
assert_contains "Unknown argument: --bogus" "$out" "and is named"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
