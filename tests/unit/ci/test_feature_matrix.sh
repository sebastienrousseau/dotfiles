#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/feature-matrix.py (P1.34 / F60).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCRIPT="$REPO_ROOT/tools/ci/feature-matrix.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/feature-matrix-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "feature_matrix_lists_all_boolean_flags_from_chezmoidata"
out="$(python3 "$SCRIPT" --repo "$REPO_ROOT" --list)"
assert_equals 0 $? "--list exits 0"
assert_contains "dms=false" "$out" "toggles default-true dms to false"
assert_contains "zellij=true" "$out" "toggles default-false zellij to true"

if command -v chezmoi >/dev/null 2>&1; then
  test_start "feature_matrix_catches_broken_template_behind_off_flag"
  mkdir -p "$WORK/bad/defaults"
  printf '[features]\nmyflag = false\n' >"$WORK/bad/defaults/.chezmoidata.toml"
  printf '{{- if .features.myflag }}{{ .does_not_exist }}{{- end }}\n' >"$WORK/bad/defaults/dot_broken.tmpl"
  err="$(python3 "$SCRIPT" --repo "$WORK/bad" 2>&1)"
  rc=$?
  assert_equals 1 "$rc" "broken template behind off flag fails"
  assert_contains "FAIL myflag=true" "$err" "reports failing flag"

  test_start "feature_matrix_passes_valid_fixture"
  printf '{{- if .features.myflag }}ok{{- end }}\n' >"$WORK/bad/defaults/dot_broken.tmpl"
  python3 "$SCRIPT" --repo "$WORK/bad" >/dev/null 2>&1
  assert_equals 0 $? "valid fixture passes"
fi

test_summary
