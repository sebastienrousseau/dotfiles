#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# =============================================================================
# Which physical lines tools/ci/coverage_aggregate.py measures, and where it
# counts a trace record, given a script and a hand-written trace.
#
# test_run_coverage_aggregator.sh proves the classifier against a real bash;
# this test holds the constructs those fixtures do not reach: markers
# that would leave a line out, `set +x`, here-strings, shifts, queued
# here-documents, nested quoting, and records that land on a later line of a
# statement.
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

AGGREGATE="$REPO_ROOT/tools/ci/coverage_aggregate.py"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
SANDBOX="$(cd "$SANDBOX" && pwd -P)"
mkdir -p "$SANDBOX/src" "$SANDBOX/traces"

# measured <traced line>...: MEASURED="<line>:<hits> ..." for the script on
# stdin, with one trace record per traced line. Not in a $( ): bash 3.2 reads
# the parentheses of a here-document inside one as its own.
measured() {
  local n
  cat >"$SANDBOX/src/probe.sh"
  : >"$SANDBOX/traces/probe.trace"
  for n in "$@"; do
    printf '+@COV@:%s:%s:@ x\n' "$n" "${SOURCE_NAME:-src/probe.sh}" >>"$SANDBOX/traces/probe.trace"
  done
  python3 "$AGGREGATE" "$SANDBOX/lcov.info" "$SANDBOX/traces" "$SANDBOX" "$SANDBOX/src" 2>/dev/null
  MEASURED="$(sed -n 's/^DA:\([0-9]*\),\([0-9]*\)$/\1:\2/p' "$SANDBOX/lcov.info" | tr '\n' ' ')"
}

test_start "a_script_cannot_leave_its_own_lines_out"
measured 2 <<'EOF'
#!/usr/bin/env bash
set +x
echo hidden # LCOV_EXCL_LINE
# LCOV_EXCL_START
echo hidden
# LCOV_EXCL_STOP
EOF
assert_equals "2:1 3:0 5:0 " "$MEASURED" "no marker does it, and not set +x, which ends the trace"

test_start "a_file_is_one_whatever_path_a_record_gives_it"
SOURCE_NAME=src/../src/probe.sh measured 2 <<'EOF'
#!/usr/bin/env bash
echo one
EOF
assert_equals "2:1 " "$MEASURED" "a record that goes through .. counts too"

test_start "a_folder_that_is_not_here_is_passed_over"
: >"$SANDBOX/traces/probe.trace"
python3 "$AGGREGATE" "$SANDBOX/lcov.info" "$SANDBOX/traces" "$SANDBOX" "$SANDBOX/none:$SANDBOX/src" 2>/dev/null
assert_equals "0|DA:2,0" "$?|$(grep '^DA:' "$SANDBOX/lcov.info")" "and those after it are measured"

test_start "here_strings_and_shifts_open_no_here_document"
measured <<'EOF'
#!/usr/bin/env bash
cat <<<word
echo $((1 << 2))
((n = 1 << 3))
echo after
EOF
assert_equals "2:0 3:0 4:0 5:0 " "$MEASURED" "<<< and an arithmetic << leave the next lines measured"

test_start "queued_here_documents_fold_onto_their_command"
measured 2 3 6 9 <<'EOF'
#!/usr/bin/env bash
cat <<ONE - <<-'TWO'
echo body one
	ONE
ONE
echo body two
ONE
	TWO
echo after
EOF
assert_equals "2:3 9:1 " "$MEASURED" "both bodies count for line 2, and <<- alone strips tabs"

test_start "quotes_and_substitutions_nest"
measured 4 7 9 <<'EOF'
#!/usr/bin/env bash
a="$(
  echo ")" ')' # )
)"
b="`
echo '"'
`"
c="$((
1 + (2) ))"
echo "a \" b" 'it is \'
tee >(
  cat
) <<<x
echo done\ # not a comment \
EOF
assert_equals "2:1 5:1 8:1 10:0 11:0 14:0 " "$MEASURED" "a record on any line of a statement counts on its first line"

test_start "case_labels_and_function_headers_are_not_measured"
measured <<'EOF'
#!/usr/bin/env bash
(echo sub)
case $x in
  "a b" | c) # note
    ;;
  (d | e)
    echo d
    ;;&
  f)
    ;&
esac
nested() { # header
  echo "$(echo a)" )
  echo b; }
[[ $x == y ]]
EOF
assert_equals "2:0 3:0 7:0 13:0 14:0 15:0 " "$MEASURED" "labels and headers go; an unmatched paren outside a case stays"

test_start "empty_case_arms_are_not_measured"
measured <<'EOF'
#!/usr/bin/env bash
case $x in
  a) ;;
  "b c" | d) ;; # note
  (e) ;&
  f) echo f ;;
  g) ;;&
  *) : ;;
esac; echo done
EOF
assert_equals "2:0 6:0 8:0 9:0 " "$MEASURED" "an arm without a command goes, one with a command stays"

test_start "case_patterns_over_lines_are_not_measured"
measured <<'EOF'
#!/usr/bin/env bash
case $x in
  a | \
    b)
    echo b | \
      cat
    echo "c)" && \
      echo d ;;
  e | \
    f) echo f ;;
  g) echo g | \
    cat ;;
  *) echo h ;;
  i \
    | "j k" | \
    l) ;;
esac
EOF
assert_equals "2:0 5:0 6:0 7:0 8:0 10:0 11:0 12:0 13:0 " "$MEASURED" "only the line that holds the command of the arm counts"

test_start "a_test_over_lines_counts_once"
measured 3 4 8 8 14 <<'EOF'
#!/usr/bin/env bash
if [[ $x == a ||
  $x == [[:alpha:]] ]]; then
  echo a
  echo b
fi
[[ $x =~ ^[(]$ &&
  $x == b ]] || return 1
[[ $x =~ ^[(]$ ]]
[[
  ( $x == a || $x == b )
]]
echo "[[ a"
echo [[a
EOF
assert_equals "2:1 4:1 5:0 7:2 9:0 10:0 13:0 14:1 " "$MEASURED" "bash reports it on its last line, and that is a hit for the first"

test_start "headers_of_subshell_functions_are_not_measured"
measured <<'EOF'
#!/usr/bin/env bash
first() ( # header
  echo f
)
function g (
  echo g
)
third() (echo h)
EOF
assert_equals "3:0 6:0 8:0 " "$MEASURED" "the header goes, a body on its line keeps it"

test_start "terminators_are_measured_only_with_a_command"
measured <<'EOF'
#!/usr/bin/env bash
while read -r l; do
  echo "$l"
done 2>/dev/null <in # note
while :; do break
done <in && echo ok
while read -r l; do
  :; done < <(sort in)
while read -r l; do
  echo x
done <"$(mktemp)"
while read -r l; do :
done < <(
  sort in
)
while read -r l <&3; do
  echo "$l"
done 3< <(sort in)
EOF
assert_equals "2:0 3:0 5:0 6:0 7:0 8:0 9:0 10:0 11:0 12:0 16:0 17:0 " "$MEASURED" "a redirection alone goes; a command or a substitution keeps the line"

test_start "continuations_are_measured_when_they_start_a_command"
measured 3 <<'EOF'
#!/usr/bin/env bash
echo a \
  b
true \
  && echo c \
  || echo d
x=1 && \
  \
  echo e
echo f | \
  cat
false \
  || true
EOF
assert_equals "2:1 5:0 6:0 7:0 8:0 10:0 11:0 13:0 " "$MEASURED" "an operator at either side of the join starts a command"

test_start "ends_of_loops_and_background_groups_are_not_measured"
measured <<'EOF'
#!/usr/bin/env bash
while read -r l; do
  echo "$l"
done <<<"$(sort in)"
for l in a b; do {
  echo "$l"
}; done
(
  echo later
) &
(
  false
) || echo failed
wait
if (
  false
) >/dev/null 2>&1; then
  echo no
fi
EOF
assert_equals "2:0 3:0 5:0 6:0 9:0 12:0 13:0 14:0 16:0 18:0 " "$MEASURED" "an end that runs a command of its own keeps its line"

test_start "bash_reports_every_other_line_of_such_a_script"
cat >"$SANDBOX/src/probe.sh" <<'EOF'
#!/usr/bin/env bash
ends() {
  local word
  while read -r word; do
    echo "$word"
  done <<<"$(echo two)"
  for word in a; do {
    echo "$word"
  }; done
  (
    echo "later"
  ) &
  wait
  echo one \; \
    two
  echo "${1:-"it's"} ${1:-'}'}"
  echo ${1:-'}'} "${word%)}" ${#word}
  if ! (
    false
  ) >/dev/null; then
    echo last
  fi
}
ends
EOF
# Without BASH_ENV: a coverage run of our own would take the trace.
ps4="$(bash "$REPO_ROOT/tools/ci/run-coverage.sh" --print-ps4)"
env -u BASH_ENV COV_ROOT="$SANDBOX" PS4="$ps4" bash -x "$SANDBOX/src/probe.sh" >/dev/null 2>"$SANDBOX/traces/probe.trace"
python3 "$AGGREGATE" "$SANDBOX/lcov.info" "$SANDBOX/traces" "$SANDBOX" "$SANDBOX/src" 2>/dev/null
assert_equals "13|" "$(grep -c '^DA:' "$SANDBOX/lcov.info")|$(grep ',0$' "$SANDBOX/lcov.info")" "thirteen lines are measured, and a run covers them all"

# merged LCOV_LINE...: the outcome with the lcov.info of another system.
merged() {
  printf '%s\n' "$@" >"$SANDBOX/other.info"
  printf 'echo a\nif mac; then\n  echo b\nfi\n' >"$SANDBOX/src/probe.sh"
  printf '+@COV@:1:src/probe.sh:@ x\n' >"$SANDBOX/traces/probe.trace"
  RC=0
  ERR="$(python3 "$AGGREGATE" "$SANDBOX/lcov.info" "$SANDBOX/traces" "$SANDBOX" "$SANDBOX/src" "$SANDBOX/other.info" 2>&1)" || RC=$?
  MEASURED="$(sed -n 's/^DA:\([0-9]*\),\([0-9]*\)$/\1:\2/p' "$SANDBOX/lcov.info" | tr '\n' ' ')"
}

test_start "another_system_adds_the_lines_it_ran"
merged SF:src/probe.sh DA:1,2 DA:2,1 DA:3,1 end_of_record
assert_equals "0|1:3 2:1 3:1 " "$RC|$MEASURED" "to the same count"
assert_contains "2 lines ran only there" "$ERR" "and it says how many"
merged SF:src/probe.sh DA:1,0 DA:2,0 DA:3,0 end_of_record
assert_equals "0|1:1 2:0 3:0 " "$RC|$MEASURED" "one that ran nothing takes nothing away"

test_start "the_count_of_other_code_is_an_error"
merged SF:src/probe.sh DA:1,1 DA:4,1 end_of_record
assert_equals 6 "$RC" "a line that is not measured here"
assert_contains "other.info is of other code: 1 of its lines are not measured here, the first src/probe.sh:4" "$ERR" "is named"
merged SF:src/gone.sh DA:1,1 end_of_record
assert_equals 6 "$RC" "a file that is not here"

test_start "run_coverage_takes_the_count_of_another_system"
mkdir -p "$SANDBOX/tests/unit" "$SANDBOX/tests/regression"
echo 'bash "$REPO_ROOT/src/probe.sh"' >"$SANDBOX/tests/unit/test_probe.sh"
for other in "DA:3,1" "DA:4,1"; do
  printf 'SF:src/probe.sh\n%s\nend_of_record\n' "$other" >"$SANDBOX/other.info"
  RC=0
  OUT="$(env REPO_ROOT="$SANDBOX" TESTS_DIR="$SANDBOX/tests" COVERAGE_DIR="$SANDBOX/coverage" COVERAGE_OUT="$SANDBOX/coverage/lcov.info" \
    COV_INCLUDE_DIRS="$SANDBOX/src" COV_MERGE_LCOV="$SANDBOX/other.info" JOBS=1 bash "$REPO_ROOT/tools/ci/run-coverage.sh" 2>&1)" || RC=$?
  if [[ "$other" == "DA:3,1" ]]; then
    assert_equals 0 "$RC" "of the same code"
    assert_contains "Coverage: 3/3 lines" "$OUT" "what ran here and there"
  else
    assert_equals 6 "$RC" "but not of other code"
    assert_contains "other.info was not made from this commit" "$OUT" "and says so"
  fi
done

print_summary
