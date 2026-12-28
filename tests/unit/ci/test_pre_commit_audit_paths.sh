#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The pre-commit audit refuses a home directory written out in a staged file
# (it works on one machine only), and has nothing to say when nothing is
# staged. Runs the audit in throwaway repositories.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

AUDIT="$REPO_ROOT/scripts/git-hooks/pre-commit-audit.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/audit-paths.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# audit FILE CONTENT: stage FILE with CONTENT (nothing when FILE is empty) in
# a fresh repository and run the audit; sets REPO, OUT and RC.
audit() {
  REPO="$(mktemp -d "$WORK/repo-XXXXXX")"
  git init -q "$REPO"
  if [[ -n "$1" ]]; then
    printf '%s\n' "$2" >"$REPO/$1"
    git -C "$REPO" add "$1"
  fi
  RC=0
  OUT="$(cd "$REPO" && bash "$AUDIT" 2>&1)" || RC=$?
}
# A home path, put together here so that this file has none.
home() { printf 'cd "/%s/%s/src"' "$1" "$2"; }

test_start "nothing_staged_passes"
audit "" ""
assert_equals "0" "$RC" "exits 0"
assert_contains "No files staged. Skipping." "$OUT" "says so"

test_start "a_literal_home_path_fails"
for path in "$(home home alice)" "$(home Users alice)"; do
  audit run.conf "$path"
  assert_equals "1" "$RC" "$path exits 1"
  assert_contains "Literal home paths detected" "$OUT" "says why"
  assert_contains "      run.conf:$path" "$OUT" "and where"
  assert_contains "Audit failed." "$OUT" "and the verdict"
done

test_start "portable_paths_pass"
for path in 'cd "$HOME/src"' 'cd "/home/$USER/src"' "$(home home linuxbrew)"; do
  audit run.conf "$path"
  assert_equals "0" "$RC" "$path passes"
done

test_start "the_signature_goes_above_the_license"
audit README.md '# Title

## License

MIT'
assert_equals "0" "$RC" "exits 0"
assert_equals '# Title

---

**THE ARCHITECT**
**THE ENGINE**

---

## License

MIT' "$(sed 's/^\(\*\*THE [A-Z]*\*\*\).*/\1/' "$REPO/README.md")" "the footer is added once, before the licence"
assert_equals "$(cat "$REPO/README.md")" "$(git -C "$REPO" show :README.md)" "and staged"

test_start "a_merge_marker_fails"
audit notes.txt "one
<<""<<<<< HEAD
two"
assert_equals "1" "$RC" "exits 1"
assert_contains "Unresolved merge markers found in staged files:" "$OUT" "says why"
assert_contains "      notes.txt" "$OUT" "and where"

test_start "one_result_per_line"
esc="$(printf '\033')"
plain="$(sed "s/$esc\[[0-9;]*m//g" <<<"$OUT")"
assert_equals "0" "$(grep -cF '\n' <<<"$plain")" "no line shows a backslash and an n"
assert_equals "1" "$(grep -cE 'hardcoded paths\.\.\. PASSED$' <<<"$plain")" "a result ends its line"

print_summary
