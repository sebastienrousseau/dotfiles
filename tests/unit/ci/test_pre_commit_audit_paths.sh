#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The pre-commit audit fails on home folders written out in full and on
# unresolved merge markers, lists the lines or files, and passes a clean
# commit. Runs the audit in throwaway repositories.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

AUDIT="$REPO_ROOT/scripts/git-hooks/pre-commit-audit.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/audit-paths.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# audit <file> <content>: stage the file in a fresh repository and run the
# audit there; sets OUT (without colours) and RC.
audit() {
  local repo
  repo="$(mktemp -d "$WORK/repo-XXXXXX")"
  git init -q "$repo"
  printf '%b' "$2" >"$repo/$1"
  git -C "$repo" add "$1"
  RC=0
  OUT="$(cd "$repo" && bash "$AUDIT" 2>&1)" || RC=$?
  OUT="$(sed $'s/\x1b\\[[0-9;]*m//g' <<<"$OUT")"
}

# The home folder and the markers are put together here, so that this file
# passes the audit it tests.
USERS="/Use""rs"

test_start "audit_literal_home_path_fails"
audit conf.txt "root = $USERS/someone/x\nhome = \$HOME\n"
assert_equals 1 "$RC" "a home folder written out fails"
assert_contains "Literal home paths detected (use \$HOME or ~ instead):" "$OUT" "the reason is given"
assert_contains "      conf.txt:root = $USERS/someone/x" "$OUT" "the line is listed"
assert_contains "Audit failed." "$OUT" "the audit ends as failed"

test_start "audit_home_variable_passes"
audit conf.txt 'root = $HOME/x\n'
assert_equals 0 "$RC" "the variable passes"
assert_contains "Audit passed." "$OUT" "the audit ends as passed"

test_start "audit_merge_marker_fails"
audit notes.txt "one\n<<""<<<<< HEAD\ntwo\n"
assert_equals 1 "$RC" "a conflict marker fails"
assert_contains "Unresolved merge markers found in staged files:" "$OUT" "the reason is given"
assert_contains "      notes.txt" "$OUT" "the file is listed"

test_start "audit_prints_one_result_per_line"
assert_equals 0 "$(grep -cF '\n' <<<"$OUT")" "no line shows a backslash and an n"
assert_true "grep -qE 'hardcoded paths\.\.\. PASSED\$' <<<\"\$OUT\"" "a result ends its line"

print_summary
