#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Regression for: 7efd2a54 (v0.2.538 removed commands that the benchmark still named)
# shellcheck disable=SC1090,SC1091
# benches/run-cases.txt against the commands that exist.
#
# In December 2026 92 of its 156 cases named commands removed in 0.2.538. Each
# answered "was removed" and exited 127, the benchmark recorded -1, and the
# job stayed green. The benchmark now fails on an exit status the table does
# not expect; this says it sooner, and says what the benchmark cannot: which
# commands have no case.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bench-cases.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
COMMANDS="$REPO_ROOT/lib/dot/data/commands.txt"

# rows <table>: its lines without comments.
rows() { grep -vE '^(#|$)' "$1"; }

# malformed <table>: rows of none of the shapes its header describes.
malformed() {
  rows "$1" | grep -vE '^[a-z0-9-]+\|[^|]*\|[0-9]+(/[0-9]+)*\|[0-9]+\|[0-9]+$' |
    grep -vE '^help:\*\|\|0\|[0-9]+\|[0-9]+$' |
    grep -vE '^help:[a-z-]+\|\|[0-9]+$' | grep -vE '^-\|[a-z ]+\|[^|]+$'
}

# repeated_ids <table>
repeated_ids() { rows "$1" | cut -d'|' -f1 | grep -vx -- - | sort | uniq -d; }

# low_budgets <table>: budgets under 50 ms, which noise alone would break.
low_budgets() { rows "$1" | awk -F'|' 'NF == 5 && ($4 < 50 || $5 < 50) { print $1 }'; }

# removed_names <table>: cases that run a removed name without expecting 127.
removed_names() {
  rows "$1" | awk -F'|' '
    FNR == NR { if ($1 == "alias" && $3 == "removed") gone[$2] = 1; next }
    $1 == "-" || $1 ~ /^help:/ || $3 == "127" { next }
    { n = split($2, w, " "); name = ""
      for (i = 1; i <= n; i++) {
        name = (i == 1 ? w[1] : name " " w[i])
        if (name in gone) { print $1 ": dot " name; next }
      } }' "$COMMANDS" -
}

# uncovered <table>: commands that no case runs and no `-` row explains. One
# that changes something counts only in a `do-` case, which gives it a home
# and a repository of its own.
uncovered() {
  rows "$1" | awk -F'|' '
    FNR == NR { if ($1 == "cmd") effect[$2] = $4; next }
    $1 ~ /^help:/ { next }
    { n = split($2, w, " "); name = ""
      for (i = 1; i <= n; i++) {
        name = (i == 1 ? w[1] : name " " w[i])
        if (effect[name] == "read" || $1 == "-" || $1 ~ /^do-/) delete effect[name]
      } }
    END { for (c in effect) if (effect[c] != "") print c }' "$COMMANDS" - | sort
}

# unknown_reasons <table>: `-` rows for what is no command.
unknown_reasons() {
  rows "$1" | awk -F'|' 'FNR == NR { if ($1 == "cmd") known[$2]; next } $1 == "-" && !($2 in known) { print $2 }' "$COMMANDS" -
}

CASES="$REPO_ROOT/benches/run-cases.txt"

test_start "bench_cases_are_well_formed"
assert_empty "$(malformed "$CASES")" "every row has one of the shapes, and a case both its budgets"
assert_empty "$(repeated_ids "$CASES")" "every id is there once"
assert_empty "$(low_budgets "$CASES")" "no budget is under 50 ms"
assert_equals "1" "$(grep -c '^help:\*|' "$CASES")" "the --help cases have theirs"

test_start "bench_cases_run_no_removed_name"
assert_empty "$(removed_names "$CASES")" "no case runs a name that was removed"

test_start "bench_cases_cover_every_command"
assert_empty "$(uncovered "$CASES")" "every command has a case, or a reason for having none"
assert_empty "$(unknown_reasons "$CASES")" "and every reason is for a command"

# Each check, against a table with one fault.
test_start "bench_cases_checks_find_the_fault"
printf 'a|config status||60|60\nb|config status|0\n' >"$WORK/shape"
printf 'a|config status|0|60|60\na|config diff|0|60|60\n' >"$WORK/twice"
printf 'old|heal --dry-run|0|60|60\ntold|heal|127|60|60\n' >"$WORK/removed"
printf 'a|config status|0|50|49\nb|config diff|0|49|50\nc|help|0|50|50\n' >"$WORK/low"
grep -vE '^(status|do-theme-set)\|' "$CASES" >"$WORK/missing"
printf 'theme-set|theme set maui-dark|0|60|60\n' >>"$WORK/missing"
printf -- '-|theme paint|a reason\n' >"$WORK/reason"
assert_equals "a|config status||60|60
b|config status|0" "$(malformed "$WORK/shape")" "a row without a status, and one without budgets"
assert_equals "a
b" "$(low_budgets "$WORK/low")" "a budget under the floor, of either system"
assert_equals "a" "$(repeated_ids "$WORK/twice")" "an id used twice"
assert_equals "old: dot heal" "$(removed_names "$WORK/removed")" "a removed name, unless its 127 is expected"
assert_equals "config status
theme set" "$(uncovered "$WORK/missing")" "a command without a case, and one that changes the machine it is timed on"
assert_equals "theme paint" "$(unknown_reasons "$WORK/reason")" "a reason for what is no command"

print_summary
