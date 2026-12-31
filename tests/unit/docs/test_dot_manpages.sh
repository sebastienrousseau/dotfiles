#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The man pages (ADR-020, N0.4, N12): tools/docs/gen_manpages.py writes
# dot(1) and one dot-<domain>(1) per domain from the command table. The pages
# are build products, not committed (WP-B3.1). Every domain has a page and
# every command appears on its domain's page.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_manpages.py"
WRAP="$REPO_ROOT/tools/docs/generate-manpage.sh"
TABLE="$REPO_ROOT/lib/dot/data/commands.txt"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-man.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
MAN="$WORK/man1"

test_start "generator_writes_the_pages"
rc=0
python3 "$GEN" --root "$REPO_ROOT" --outdir "$MAN" >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "tools/docs/gen_manpages.py --outdir: $(cat "$WORK/out")"

test_start "one_page_per_domain_with_every_command"
missing=""
while IFS='|' read -r rec key _; do
  case "$rec" in
    dom) [[ -f "$MAN/dot-$key.1dot" ]] || missing="$missing dot-$key.1dot" ;;
    cmd)
      d="${key%% *}"
      grep -qF ".B dot ${key//-/\\-}" "$MAN/dot-$d.1dot" 2>/dev/null || missing="$missing $key"
      ;;
  esac
done <"$TABLE"
assert_equals "" "$missing" "each domain has a page listing each of its commands"
assert_file_contains "$MAN/dot-doctor.1dot" '.B \-\-runs, \-r \fIcount\fR' "a command's flags, with the value they take"
assert_file_contains "$MAN/dot.1" ".BR dot\\-system (1)" "dot(1) points at each domain's page"
assert_file_contains "$MAN/dot.1" "Unknown command, removed name or missing plugin" "and lists the exit codes"

test_start "a_program_of_the_same_name_keeps_its_own_page"
assert_equals "dot.1" "$(cd "$MAN" && echo *.1)" "dot-<domain>.1 is left to the program's package"
if [[ -n "$(type -P man)" ]] && MANPATH="$MAN/.." man -w dot-top >/dev/null 2>&1; then
  assert_contains "dot-top.1dot" "$(MANPATH="$MAN/.." man -w dot-top)" "man finds the page of the domain"
  printf '.TH DOT-TOP 1\n.SH NAME\ndot-top - the program\n' >"$MAN/dot-top.1"
  assert_equals "dot-top.1" "$(basename "$(MANPATH="$MAN/.." man -w dot-top)")" "and that of the program first"
  rm "$MAN/dot-top.1"
else
  test_skip "there is no man that finds pages by MANPATH"
fi

test_start "output_writes_dot1_and_the_domain_pages"
rc=0
bash "$WRAP" --output "$WORK/build/man1/dot.1" >/dev/null 2>&1 || rc=$?
assert_equals "0" "$rc" "--output writes"
want_pages=("$MAN"/*) got_pages=("$WORK/build/man1"/*)
assert_equals "${#want_pages[@]}" "${#got_pages[@]}" "every page beside FILE"
rc=0
bash "$WRAP" --output >/dev/null 2>&1 || rc=$?
assert_equals "2" "$rc" "--output needs a path"
rc=0
bash "$WRAP" --bogus >/dev/null 2>&1 || rc=$?
assert_equals "2" "$rc" "an unknown flag exits 2"

rc=0
bash "$WRAP" --output "$WORK/other/page.1" >/dev/null 2>&1 || rc=$?
assert_equals "0" "$rc" "--output to another name writes"
assert_file_contains "$WORK/other/page.1" ".TH DOT 1" "dot(1) under that name"

test_start "command_index_generator"
INDEX="$REPO_ROOT/tools/docs/generate-command-index.sh"
rc=0
bash "$INDEX" --check >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "tools/docs/generate-command-index.sh --check passes on the repository"
assert_file_contains "$WORK/out" "command-index.md is in sync" "and checks rather than writes"
rc=0
bash "$INDEX" --bogus >/dev/null 2>&1 || rc=$?
assert_equals "2" "$rc" "an unknown flag exits 2"

test_start "pages_pass_mandoc_lint"
if command -v mandoc >/dev/null 2>&1; then
  : >"$WORK/lint"
  for f in "$MAN"/dot*; do mandoc -T lint -W warning "$f" >>"$WORK/lint" 2>&1 || true; done
  assert_equals "" "$(cat "$WORK/lint")" "no mandoc warnings"
else
  test_skip "mandoc is not installed"
fi

echo ""
print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
