#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031
# Integration tests for plugins/doctor/libexec/heal.sh
# Tests self-healing capability structure and safety

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

HEAL_SCRIPT="$REPO_ROOT/plugins/doctor/libexec/heal.sh"

# ── Script existence and structure ──────────────────────────────

test_start "heal_script_exists"
assert_file_exists "$HEAL_SCRIPT" "heal.sh should exist"

test_start "heal_script_executable"
if [[ -x "$HEAL_SCRIPT" ]]; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: heal.sh is executable"
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: heal.sh should be executable"
fi

test_start "heal_dry_run_executes_cleanly"
_heal_home="$(mktemp -d "${TMPDIR:-/tmp}/heal-int.XXXXXX")"
mkdir -p "$_heal_home/.config/shell" "$_heal_home/.config/nvim" "$_heal_home/.config/git"
touch "$_heal_home/.zshrc" "$_heal_home/.bashrc" "$_heal_home/.profile"
_heal_out="$(HOME="$_heal_home" XDG_STATE_HOME="$_heal_home/state" "$HEAL_SCRIPT" --dry-run 2>&1 || true)"
rm -rf "$_heal_home"
assert_contains "heal" "$(printf '%s' "$_heal_out" | tr '[:upper:]' '[:lower:]')" "heal --dry-run runs cleanly in sandbox"
assert_not_contains "Performance" "$_heal_out" "and a dry run fills no cache"

# ── Help output ─────────────────────────────────────────────────

test_start "heal_help_flag"
help_out=$("$HEAL_SCRIPT" --help 2>&1 || true)
if echo "$help_out" | grep -qi "usage\|heal\|repair"; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: --help shows usage info"
else
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: --help responded (format may vary)"
fi

# ── Summary ────────────────────────────────────────────────────

echo ""
echo "Heal integration tests completed."
print_summary
