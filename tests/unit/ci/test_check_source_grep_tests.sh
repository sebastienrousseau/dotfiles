#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural except tools/ci/check-source-grep-tests.py
# shellcheck disable=SC1090,SC1091,SC2016
# The source-grep ratchet (tools/ci/check-source-grep-tests.py) must flag a
# test that inspects source text, pass one that runs the code, skip a
# declared structural test, and hold every file at or below its baseline
# ceiling. Each case runs the lint on a throwaway repo with three tests.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

LINT="$REPO_ROOT/tools/ci/check-source-grep-tests.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/srcgrep-lint.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/repo/scripts" "$WORK/repo/tests/unit" "$WORK/repo/tools/ci"
printf '#!/usr/bin/env bash\necho ok\n' >"$WORK/repo/scripts/thing.sh"

# Greps the source through a variable, through a literal path, and inside
# an assignment's command substitution: three hits.
cat >"$WORK/repo/tests/unit/test_greps.sh" <<'EOF'
#!/usr/bin/env bash
THING="$REPO_ROOT/scripts/thing.sh"
assert_file_contains "$THING" "echo ok" "prints ok"
grep -q 'echo' "$REPO_ROOT/scripts/thing.sh"
first_line=$(head -n 1 "$THING")
bash "$THING" >/dev/null
EOF
# Runs the code and asserts on its output: no hits.
cat >"$WORK/repo/tests/unit/test_runs.sh" <<'EOF'
#!/usr/bin/env bash
THING="$REPO_ROOT/scripts/thing.sh"
out="$(bash "$THING")"
[[ "$out" == ok ]] || exit 1
grep -q ok <<<"$out"
EOF
# The same behind `if`, `if !` and as a syntax check, which the lint once
# did not see; parsing a file and then running it is one hit.
cat >"$WORK/repo/tests/unit/test_hidden.sh" <<'EOF'
#!/usr/bin/env bash
THING="$REPO_ROOT/scripts/thing.sh"
if grep -q 'echo' "$THING" 2>/dev/null; then echo yes; fi
if ! grep -q 'echo' "$THING"; then echo no; fi
if bash -n "$THING" 2>/dev/null; then echo parses; fi
bash -n "$THING"
if bash "$THING" | grep -q ok; then echo runs; fi
if [[ -f "$THING" ]]; then echo there; fi
EOF
# Declared structural: greps source by design, skipped by the lint.
cat >"$WORK/repo/tests/unit/test_lint.sh" <<'EOF'
#!/usr/bin/env bash
# test-kind: structural
grep -q '#!/usr/bin/env bash' "$REPO_ROOT/scripts/thing.sh"
EOF

run_lint() {
  rc=0
  (cd "$WORK/repo" && python3 "$LINT" "$@") >"$WORK/out" 2>"$WORK/err" || rc=$?
}

# ── No baseline: every finding fails, with file:line ───────────────
test_start "srcgrep_flags_source_inspection_without_baseline"
run_lint
assert_equals "1" "$rc" "exit 1 on findings"
assert_file_contains "$WORK/out" "tests/unit/test_greps.sh:3: assert_file_contains reads source \$THING" "variable operand named"
assert_file_contains "$WORK/out" "tests/unit/test_greps.sh:4: grep reads source scripts/thing.sh" "literal operand named"
assert_file_contains "$WORK/out" "tests/unit/test_greps.sh:5: head reads source \$THING" "assignment substitution named"
assert_equals "3 4 5 6" "$(sed -n 's/^tests\/unit\/test_hidden.sh:\([0-9]*\): .*/\1/p' "$WORK/out" | tr '\n' ' ' | sed 's/ $//')" "behind a keyword and as bash -n"
assert_equals "0" "$(grep -c 'test_runs.sh' "$WORK/out")" "a test that runs the code is not flagged"
assert_equals "0" "$(grep -c 'test_lint.sh' "$WORK/out")" "a declared structural test is skipped"
assert_file_contains "$WORK/err" "7 line(s) inspect source text (4 tests scanned)" "totals reported"

# ── --report never fails ───────────────────────────────────────────
test_start "srcgrep_report_mode_only_counts"
run_lint --report
assert_equals "0" "$rc" "report mode exits 0"
assert_equals "0" "$(wc -c <"$WORK/out" | tr -d ' ')" "report mode prints no findings"

# ── --write-baseline records the ceiling and the lint then passes ──
test_start "srcgrep_baseline_written_and_honoured"
run_lint --write-baseline
assert_equals "0" "$rc" "writing the baseline succeeds"
assert_file_contains "$WORK/repo/tools/ci/source-grep-baseline.txt" "   3 tests/unit/test_greps.sh" "ceiling recorded per file"
run_lint
assert_equals "0" "$rc" "at the ceiling the lint passes"

# ── Above the ceiling, or a new file, fails ─────────────────────────
test_start "srcgrep_regression_above_ceiling_fails"
printf 'grep -q ok "$THING"\n' >>"$WORK/repo/tests/unit/test_greps.sh"
run_lint
assert_equals "1" "$rc" "one more source grep fails"
assert_file_contains "$WORK/err" "tests/unit/test_greps.sh: 4 line(s), ceiling 3" "names the file and ceiling"
test_start "srcgrep_new_file_not_in_baseline_fails"
sed -i.bak '$d' "$WORK/repo/tests/unit/test_greps.sh" && rm -f "$WORK/repo/tests/unit/test_greps.sh.bak"
printf '#!/usr/bin/env bash\nassert_file_contains "$REPO_ROOT/scripts/thing.sh" ok\n' >"$WORK/repo/tests/unit/test_newgrep.sh"
run_lint
assert_equals "1" "$rc" "a new source-grep test fails"
assert_file_contains "$WORK/err" "tests/unit/test_newgrep.sh: not in the baseline" "names the new file"
rm -f "$WORK/repo/tests/unit/test_newgrep.sh"

# ── Below the ceiling passes and invites a ratchet ─────────────────
test_start "srcgrep_below_ceiling_passes_and_suggests_ratchet"
sed -i.bak '/^grep -q .echo/d' "$WORK/repo/tests/unit/test_greps.sh" && rm -f "$WORK/repo/tests/unit/test_greps.sh.bak"
run_lint
assert_equals "0" "$rc" "below the ceiling passes"
assert_file_contains "$WORK/err" "1 line(s) below the ceiling" "ratchet suggested"

# ── Feature-matrix rows that accept 0 or 1 with no outcome assertion ─
test_start "srcgrep_flags_permissive_feature_matrix_rows"
cat >"$WORK/repo/tests/unit/test_fm_rows.sh" <<'EOF'
#!/usr/bin/env bash
test_fm_run_without_outcome() {
  fm_run thing
  fm_expect_rc_in 0 1
}
test_fm_with_outcome() {
  fm_run thing
  fm_expect_rc_in 0 1 # host-dependent: explained here
  fm_expect_out "ok"
}
test_fm_run_with_exact_status() {
  fm_run thing
  fm_expect_rc 0
}
EOF
run_lint tests/unit/test_fm_rows.sh
assert_equals "1" "$rc" "a bare permissive row fails"
assert_file_contains "$WORK/out" "tests/unit/test_fm_rows.sh:4: fm_expect_rc_in 0 1 with no outcome assertion" "the bare row is named"
assert_equals "1" "$(grep -c 'fm_expect_rc_in' "$WORK/out")" "a permissive row with an outcome assertion is not flagged"
rm -f "$WORK/repo/tests/unit/test_fm_rows.sh"

# ── The real tree is at or below its baseline ──────────────────────
# ── awk -f runs a program; awk on a program's text reads it ─────────
test_start "srcgrep_awk_program_file_is_execution"
AWK_REPO="$WORK/awkrepo"
mkdir -p "$AWK_REPO/scripts" "$AWK_REPO/tests/unit" "$AWK_REPO/tools/ci"
printf '{ print $1 }\n' >"$AWK_REPO/scripts/prog.awk"
cat >"$AWK_REPO/tests/unit/test_awk.sh" <<'EOF'
PROG="$REPO_ROOT/scripts/prog.awk"
out="$(awk -v X=1 -f "$REPO_ROOT/scripts/prog.awk" data.txt)"
out="$(awk -f "$PROG" data.txt)"
grep -c print "$REPO_ROOT/scripts/prog.awk"
awk '/print/' "$PROG"
EOF
rc=0
(cd "$AWK_REPO" && python3 "$LINT") >"$WORK/awk.out" 2>&1 || rc=$?
assert_equals "4,5" "$(grep -oE 'test_awk.sh:[0-9]+' "$WORK/awk.out" | cut -d: -f2 | paste -sd, -)" "the two -f runs pass; grep and awk on the text are flagged"

# ── Which commands of a line count, and once per line ───────────────
test_start "srcgrep_names_one_operand_per_line"
SHAPES="$WORK/shapes"
mkdir -p "$SHAPES/tests/unit" "$SHAPES/tools/ci"
cat >"$SHAPES/tests/unit/test_shapes.sh" <<'EOF'
local THING="$REPO_ROOT/lib/thing.sh"
# grep -q ok "$THING"
true && grep -q a "${THING}" | sed -n 1p "$THING"
grep -q a "$THINGS"
cp "$THING" "$WORK/copy.sh"; cat "$SCRIPT_DIR/../../bin/tool"
empty="$(
assert_true "bash -n '$THING'" "parses"
echo x # grep a "$THING"
wc -l "$ROOT/install.sh" "$THING"
EOF
rc=0
(cd "$SHAPES" && python3 "$LINT") >"$WORK/shapes.out" 2>/dev/null || rc=$?
assert_equals "1" "$rc" "findings fail"
assert_equals "3: grep reads source \$THING
5: cat reads source bin/tool
7: bash -n reads source \$THING
9: wc reads source install.sh" "$(sed 's/^[^:]*://' "$WORK/shapes.out")" \
  "comments, copies and other variables pass; a path wins over a variable"

# ── Every place the product keeps code or configuration counts ──────
# lint_lines: leaves in HITS the numbers of the lines, given on stdin, that
# the lint reports.
REACH="$WORK/reach"
mkdir -p "$REACH/tests/unit/deep" "$REACH/tools/ci"
lint_lines() {
  cat >"$REACH/tests/unit/deep/test_reach.sh"
  HITS="$(cd "$REACH" && python3 "$LINT" 2>/dev/null | sed 's/^[^:]*:\([0-9]*\):.*/\1/' | tr '\n' ' ')"
}

# One grep of each tracked file. What the lint passes over is written out, so
# a new folder is either covered or shows up here.
test_start "srcgrep_every_tracked_file_is_source_but_prose"
(cd "$REPO_ROOT" && git ls-files) | grep -v '[^A-Za-z0-9_./@+-]' >"$WORK/tracked"
assert_true "[[ $(wc -l <"$WORK/tracked") -gt 1000 ]]" "the list of tracked files is there"
sed 's|.*|grep -q x "$REPO_ROOT/&"|' "$WORK/tracked" >"$WORK/greps"
lint_lines <"$WORK/greps"
tr ' ' '\n' <<<"$HITS" >"$WORK/reported"
awk 'NR == FNR { seen[$1] = 1; next } !(FNR in seen)' "$WORK/reported" "$WORK/tracked" >"$WORK/passed"
assert_equals "" "$(grep -vE '^(tests|LICENSES)/|^docs/.*\.md$|^[^/]*\.md$|^(CITATION\.cff|DCO|LICENSE-[A-Z]+|llms\.txt)$' "$WORK/passed")" \
  "nothing else is passed over"
assert_equals "0" "$(grep -cE '^(plugins|benches|share|pkg|nix|registry|security|templates|fuzz|\.github|\.devcontainer)/|^install\.sh$' "$WORK/passed")" \
  "the folders the lint once left out are covered"

test_start "srcgrep_a_folder_added_today_is_source"
lint_lines <<'EOF'
grep -q x "$REPO_ROOT/brand-new-folder/tool.sh"
assert_file_contains "$REPO_ROOT/newfile.toml" "x"
EOF
assert_equals "1 2 " "$HITS" "with no list to add it to"

test_start "srcgrep_sees_through_the_shape_of_a_line"
lint_lines <<'EOF'
assert_file_contains \
  "$REPO_ROOT/share/x.toml" "x"
v="$(grep '#' "$REPO_ROOT/share/x.toml")"
assert_equals "1" "$(grep -c x "$REPO_ROOT/share/x.toml")"
assert_true "grep -q x '$REPO_ROOT/share/x.toml'"
for f in "$REPO_ROOT"/share/*.toml; do
  grep -q x "$f"
done
while IFS= read -r g; do
  grep -q x "$g"
done < <(find "$REPO_ROOT/share" -name '*.toml')
awk '
  /x/ { print }' "$REPO_ROOT/share/x.toml"
EOF
assert_equals "1 3 4 5 7 10 13 " "$HITS" "continued, quoted, substituted, looped over and spanning lines"

test_start "srcgrep_a_path_put_together_is_source"
lint_lines <<'EOF'
rel=share/x.toml
grep -q x "$REPO_ROOT/$rel"
grep -q x "$SCRIPT_DIR/../../../pkg/x.spec"
grep -q x "$SCRIPT_DIR/../../fixtures/x.txt"
EOF
assert_equals "2 3 " "$HITS" "from a variable or by walking up; the tests' own files are not"

test_start "srcgrep_a_copy_an_output_and_a_table_are_no_source"
lint_lines <<'EOF'
sed -n '/^f()/,/^}/p' "$REPO_ROOT/lib/x.sh" >"$WORK/f.sh"
cat "$WORK/in" >"$REPO_ROOT/out/x"
printed="$(bash "$REPO_ROOT/lib/x.sh")"
grep -q x "$printed"
awk '{ print $1 }' "$REPO_ROOT/share/sums.sha256"
grep -q x "$REPO_ROOT/docs/guide.md"
REPO="$WORK/repo"
grep -q x "$REPO/lib/x.sh"
EOF
assert_equals "" "$HITS" "part of a script taken out to run it, a file written, a sandbox under a root's name"

test_start "srcgrep_empty_baseline_has_only_its_header"
: >"$SHAPES/tests/unit/test_shapes.sh"
assert_equals "baseline: 0 file(s), 0 line(s) -> tools/ci/source-grep-baseline.txt" \
  "$(cd "$SHAPES" && python3 "$LINT" --write-baseline 2>&1)" "nothing to record"
assert_equals "3" "$(grep -c '^#' "$SHAPES/tools/ci/source-grep-baseline.txt")" "the header stays"
assert_equals "3" "$(wc -l <"$SHAPES/tools/ci/source-grep-baseline.txt" | tr -d ' ')" "and nothing else"

test_start "srcgrep_repo_holds_its_baseline"
rc=0
(cd "$REPO_ROOT" && python3 "$LINT") >"$WORK/repo.out" 2>"$WORK/repo.err" || rc=$?
assert_equals "0" "$rc" "no test file exceeds tools/ci/source-grep-baseline.txt"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
