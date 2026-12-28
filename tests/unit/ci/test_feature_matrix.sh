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

test_start "pairs_move_both_flags_off_their_default"
pairs="$(python3 "$SCRIPT" --repo "$REPO_ROOT" --list --pairwise)"
assert_contains "dms=false,zellij=true" "$pairs" "a flag that is on by default is tried off"
assert_not_contains "dms=true" "$pairs" "and not left as it is"
flags="$(python3 "$SCRIPT" --repo "$REPO_ROOT" --list | grep -c =)"
assert_equals "$((flags * (flags - 1) / 2 + flags + 2))" "$(wc -l <<<"$pairs" | tr -d ' ')" \
  "every pair, each flag alone, none and all"

command -v chezmoi >/dev/null 2>&1 || {
  echo "  skipped: chezmoi is not installed, so nothing was rendered"
  test_summary
  exit
}

FIX="$WORK/fix/defaults"
mkdir -p "$FIX/dot_config"
printf '[features]\none = false\ntwo = false\n' >"$FIX/.chezmoidata.toml"
matrix() { python3 "$SCRIPT" --repo "$WORK/fix" "$@" 2>&1; }

# fails <file> <text> <message> [option]: that template fails the matrix.
fails() {
  local out rc=0
  printf '%b' "$2" >"$FIX/$1"
  out="$(matrix ${4:+"$4"})" || rc=$?
  assert_equals 1 "$rc" "$1 fails"
  assert_contains "$3" "$out" "and says which flags and why"
  rm "${FIX:?}/$1"
}

test_start "templates_that_are_right_pass"
printf '{{ if .features.one }}export A=1{{ end }}\n' >"$FIX/dot_good.sh.tmpl"
out="$(matrix --pairwise)"
assert_equals 0 $? "nothing to report ($out)"
assert_contains "5/5" "$out" "none, one, two, both, and all"

test_start "a_template_that_does_not_render"
fails dot_broken.tmpl '{{ if .features.one }}{{ .does_not_exist }}{{ end }}\n' "FAIL one=true: "

# The check once linked the folders of the source, and chezmoi skips a link:
# nothing below a folder was rendered at all.
test_start "a_template_in_a_folder_counts"
fails dot_config/broken.tmpl '{{ if .features.one }}{{ .does_not_exist }}{{ end }}\n' "FAIL one=true: "

test_start "a_file_that_renders_and_does_not_parse"
fails dot_x.sh.tmpl '{{ if .features.one }}if true; then{{ end }}\n' "FAIL one=true: .x.sh"
fails dot_x.toml.tmpl 'a = 1\n{{ if .features.two }}a = 2{{ end }}\n' "FAIL two=true: .x.toml"
fails dot_x.json.tmpl '{"a": 1{{ if .features.two }},{{ end }}}\n' "FAIL two=true: .x.json"
fails run_onchange_x.sh.tmpl '#!/bin/bash\n{{ if .features.one }}fi{{ end }}\n' "FAIL one=true: x.sh"

test_start "a_missing_shell_is_not_a_pass_when_strict"
mkdir -p "$WORK/few"
for tool in bash chezmoi python3; do ln -sf "$(command -v "$tool")" "$WORK/few/$tool"; done
out="$(PATH="$WORK/few" matrix)"
assert_equals 0 $? "without zsh and fish the rest is checked ($out)"
out="$(PATH="$WORK/few" matrix --strict)"
assert_equals 1 $? "--strict asks for them"
assert_contains "not parsed: zsh, fish" "$out" "and says which are missing"

test_start "a_break_only_a_pair_shows"
fails dot_x.sh.tmpl '{{ if and .features.one .features.two }}done{{ end }}\n' "FAIL one=true,two=true: .x.sh" --pairwise

test_summary
