#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

hook_script="$REPO_ROOT/scripts/git-hooks/pre-push"

make_stub_repo() {
  local dir
  dir="$(mktemp -d)"
  mkdir -p "$dir/.git" "$dir/scripts/git-hooks" "$dir/scripts/qa" "$dir/bin"

  cat >"$dir/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
  rev-parse)
    # The hook unsets each name --local-env-vars prints.
    if [[ "${2:-}" == --local-env-vars ]]; then echo GIT_DIR; else printf '%s\n' "${STUB_REPO_ROOT:?}"; fi
    ;;
  cat-file)
    exit 0
    ;;
  rev-list)
    printf '%s\n' "abc123"
    ;;
  verify-commit)
    exit "${STUB_VERIFY_EXIT:-0}"
    ;;
  *)
    exit 0
    ;;
esac
EOF
  chmod +x "$dir/bin/git"

  cat >"$dir/scripts/qa/reliability-audit.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "audit $*"
exit "${STUB_AUDIT_EXIT:-0}"
EOF
  cat >"$dir/scripts/qa/check-version-consistency.sh" <<'EOF'
#!/usr/bin/env bash
echo "versions $*"
exit "${STUB_VERSION_EXIT:-0}"
EOF
  chmod +x "$dir/scripts/qa/reliability-audit.sh"

  printf '%s\n' "$dir"
}

test_start "git_hook_pre_push_blocks_on_audit_failure"
stub_repo="$(make_stub_repo)"
set +e
output="$(printf 'refs/heads/feat abc refs/remotes/origin/feat def\n' | PATH="$stub_repo/bin:$PATH" STUB_REPO_ROOT="$stub_repo" STUB_AUDIT_EXIT=1 bash "$hook_script" 2>&1)"
ec=$?
set -e
if [[ "$ec" -ne 0 && "$output" == "audit --unit-only" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: pre-push blocks when reliability audit fails"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: pre-push should fail when reliability audit fails"
  printf '%b\n' "    Output: $output"
fi
rm -rf "$stub_repo"

# A push that only deletes remote branches sends no commits, so there is
# nothing to audit; running the full audit there only invited flakes.
ZERO=0000000000000000000000000000000000000000
set +e # a failed assertion must not end the file before RESULTS
HOOK_OUT="$(mktemp)"
trap 'rm -f "$HOOK_OUT"' EXIT
run_hook() { # <stdin> -> exit code, audit stubbed to fail; output in $HOOK_OUT
  local repo
  repo="$(make_stub_repo)"
  printf '%s' "$1" | PATH="$repo/bin:$PATH" STUB_REPO_ROOT="$repo" STUB_AUDIT_EXIT=1 \
    bash "$hook_script" >"$HOOK_OUT" 2>&1
  local ec=$?
  rm -rf "$repo"
  return "$ec"
}

test_start "git_hook_pre_push_deletion_only_skips_audit"
run_hook "(delete) $ZERO refs/heads/old def
(delete) $ZERO refs/heads/older fed
"
ec=$?
assert_equals 0 "$ec" "deleting remote branches does not run the audit"
assert_equals "pre-push: deletion only, audit skipped" "$(cat "$HOOK_OUT")" "and says so"

test_start "git_hook_pre_push_mixed_push_still_audits"
run_hook "(delete) $ZERO refs/heads/old def
refs/heads/feat abc refs/heads/feat def
"
ec=$?
assert_equals 1 "$ec" "a push that also updates a branch is audited"
assert_equals "audit --unit-only" "$(cat "$HOOK_OUT")" "by the audit"

test_start "git_hook_pre_push_checks_the_versions_last"
repo="$(make_stub_repo)"
push() { # VAR=value: run the hook on a branch update; sets out, ec
  ec=0
  out="$(printf 'refs/heads/feat abc refs/heads/feat def\n' | env PATH="$repo/bin:$PATH" STUB_REPO_ROOT="$repo" \
    "$1" bash "$hook_script" 2>&1)" || ec=$?
}
push STUB_VERSION_EXIT=0
assert_equals "0:audit --unit-only
versions --quiet" "$ec:$out" "the audit, then the versions, and the push goes ahead"
push STUB_VERSION_EXIT=1
assert_equals 1 "$ec" "a version that drifted blocks the push"
assert_contains "check-version-consistency.sh --fix" "$out" "and the fix is named"
rm -rf "$repo"

test_start "git_hook_pre_push_blocks_unsigned_commit"
repo="$(make_stub_repo)"
out="$(printf 'refs/heads/feat abc refs/heads/feat def\n' | PATH="$repo/bin:$PATH" STUB_REPO_ROOT="$repo" \
  STUB_VERIFY_EXIT=1 bash "$hook_script" 2>&1)"
ec=$?
rm -rf "$repo"
assert_equals 1 "$ec" "an unsigned commit blocks the push"
assert_contains "Blocked: unsigned commit abc123" "$out" "the unsigned commit is named"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
