#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# tools/ci/check-proof-coverage.py fails when a feature of the product has no
# line in proofs/FEATURES.tsv, or a line names what does not exist: run on a
# small product, broken in one way at a time.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-coverage.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
CHECK="$REPO_ROOT/tools/ci/check-proof-coverage.py"
TEST=tests/unit/proofs/test_x_model.sh

# product: a product of one domain, one command, one matrix row and one flag,
# with a line for each and for every area.
product() {
  rm -rf "${WORK:?}/p"
  mkdir -p "$WORK/p/lib/dot/data" "$WORK/p/docs/reference" "$WORK/p/defaults" "$WORK/p/proofs/vectors" \
    "$WORK/p/tests/unit/proofs"
  printf 'dom|theme|list|@theme\ncmd|theme list|@theme list|read|Themes\n' >"$WORK/p/lib/dot/data/commands.txt"
  echo '| `dot theme list` | (default) | c | d | e | f | g |' >"$WORK/p/docs/reference/FEATURE-MATRIX.md"
  printf '[features]\ndms = true\n' >"$WORK/p/defaults/.chezmoidata.toml"
  printf 'a\tb\n' >"$WORK/p/proofs/vectors/x.tsv"
  printf 'theme list\t\t%s\tyes\t%s\n' all yes 'no palette' no >"$WORK/p/proofs/vectors/reads.tsv"
  echo 'proof_replay x row' >"$WORK/p/$TEST"
  printf '# A comment.\nmatrix 1\nflag 1\n' >"$WORK/p/proofs/ROUTING.txt"
  LINES="$WORK/p/proofs/FEATURES.tsv"
  {
    echo '# A comment.'
    printf '%s\n' 'domain: theme|dispatch_domain' 'command: theme list|command_runs_its_handler,Dotfiles.Reads.t' \
      'matrix: dot theme list: (default)|t' 'flag: dms|t' |
      while IFS='|' read -r name theorem; do
        printf '%s\tDotfiles.Dispatch.%s\tx\t%s\n' "$name" "$theorem" "$TEST"
      done
    PYTHONPATH="$REPO_ROOT/tools/ci" python3 -c 'import importlib, sys
for area in importlib.import_module("check-proof-coverage").AREAS:
    print(f"area: {area}", "Dotfiles.Lock.t", "x", sys.argv[1], sep="\t")' "$TEST"
  } >"$LINES"
}

# check [ARG...]: its exit status and what it said, in RC and OUT.
check() {
  RC=0
  OUT="$(python3 "$CHECK" --root "$WORK/p" "$@" 2>&1)" || RC=$?
}

# refuses WHAT MESSAGE: the check fails now, and says MESSAGE.
refuses() {
  check --no-lean
  assert_equals "1" "$RC" "$1"
  assert_contains "$2" "$OUT" "and says so"
}

test_start "proof_coverage_passes_when_every_feature_has_a_line"
product
check --no-lean
assert_equals "0" "$RC" "$OUT"
assert_contains "23 of 23 features (100.0%)" "$OUT" "all of them are counted"
assert_contains "19 have a theorem about a decision of their own" "$OUT" "and those with a theorem of their own"
assert_contains "1 have a contract that is replayed" "$OUT" "a command that reads has a contract"
assert_contains "3 only about being routed" "$OUT" "apart from the others"
assert_contains "of the commands, 0 have a theorem about what they decide, 1 a contract, 0 no code yet and 0 nothing" "$OUT" \
  "and how the commands are proved"

test_start "proof_coverage_fails_for_a_feature_without_a_line"
echo 'cmd|theme set|@theme set|write|Set' >>"$WORK/p/lib/dot/data/commands.txt"
refuses "a new command" "no line for: command: theme set"
product
echo 'zellij = false' >>"$WORK/p/defaults/.chezmoidata.toml"
refuses "a new flag" "no line for: flag: zellij"
product
echo '| `dot theme list` | --json | c | d | e | f | g |' >>"$WORK/p/docs/reference/FEATURE-MATRIX.md"
refuses "a new row of the matrix" "no line for: matrix: dot theme list: --json"

# A feature that is only reached is not proved: their number never grows.
test_start "proof_coverage_fails_for_one_more_feature_that_is_only_routed"
product
echo 'zellij = false' >>"$WORK/p/defaults/.chezmoidata.toml"
printf 'flag: zellij\tDotfiles.Dispatch.t\tx\t%s\n' "$TEST" >>"$LINES"
refuses "a new flag with a routing line" "2 features of the kind flag have only a routing theorem, and proofs/ROUTING.txt says 1: prove what the new one decides"
product
sed -i.bak 's/^flag 1/flag 2/' "$WORK/p/proofs/ROUTING.txt"
refuses "a limit that is too high" "1 features of the kind flag have only a routing theorem, and proofs/ROUTING.txt says 2: lower it"
product
rm "$WORK/p/proofs/ROUTING.txt"
refuses "no list" "proofs/ROUTING.txt says 0"

test_start "proof_coverage_writes_the_missing_routing_lines"
product
echo 'cmd|theme set|@theme set|read|Set' >>"$WORK/p/lib/dot/data/commands.txt"
printf 'a\tb\n' >"$WORK/p/proofs/vectors/dispatch.tsv"
echo 'proof_replay dispatch row' >"$WORK/p/tests/unit/proofs/test_dispatch_model.sh"
check --no-lean --add
assert_equals "proof coverage: command: theme set only reads, and has neither a theorem about what it decides nor a contract" \
  "$(grep '^proof coverage: command' <<<"$OUT")" "with --add only its proof is still to be written"
assert_file_contains "$LINES" "command: theme set	Dotfiles.Dispatch.command_runs_its_handler" "the command's"

# with_set EFFECT THEOREM: the product has `theme set` too, with that line.
with_set() {
  product
  echo "cmd|theme set|@theme set|$1|Set" >>"$WORK/p/lib/dot/data/commands.txt"
  printf 'command: theme set\t%s\tx\t%s\n' "$2" "$TEST" >>"$LINES"
}

# What a command changes is the owner's: that it is reached is not enough.
test_start "proof_coverage_fails_for_a_change_without_its_own_theorem"
for effect in write destructive; do
  with_set "$effect" Dotfiles.Dispatch.command_runs_its_handler
  refuses "a command with effect $effect" "command: theme set changes something, and no theorem says what it decides"
done
with_set write Dotfiles.Dispatch.command_runs_its_handler,Dotfiles.Reads.t
refuses "a contract of the commands that only read" "command: theme set changes something, and no theorem says what it decides"
with_set write Dotfiles.Dispatch.command_runs_its_handler,Dotfiles.Theme.t
check --no-lean
assert_equals "0" "$RC" "a theorem of its own is enough: $OUT"
printf 'command: theme set\n' >"$WORK/p/proofs/OPEN.txt"
refuses "a line of the open list that has its theorem" "proofs/OPEN.txt: command: theme set is not open: take the line out"
with_set write Dotfiles.Dispatch.command_runs_its_handler
printf '# Comment.\ncommand: theme set\n' >"$WORK/p/proofs/OPEN.txt"
check --no-lean
assert_equals "0" "$RC" "the open list lets it pass for now: $OUT"
assert_contains "1 nothing: proofs/OPEN.txt" "$OUT" "and it is counted"

# That a command is reached does not say that its status can be believed.
test_start "proof_coverage_fails_for_a_reading_command_without_a_contract"
with_set read Dotfiles.Dispatch.command_runs_its_handler
refuses "a command that only reads" "command: theme set only reads, and has neither a theorem about what it decides nor a contract"
with_set read Dotfiles.Theme.t
check --no-lean
assert_equals "0" "$RC" "a theorem of its own is enough: $OUT"
with_set read Dotfiles.Reads.t
refuses "a contract that is never run" "command: theme set: no row of reads.tsv in which it succeeds"
printf 'theme set\t\tall\tyes\tyes\n' >>"$WORK/p/proofs/vectors/reads.tsv"
refuses "one that is only seen to work" "command: theme set: no row of reads.tsv in which it fails"
printf 'theme set\t--no-such-option\tall\tyes\tno\n' >>"$WORK/p/proofs/vectors/reads.tsv"
check --no-lean
assert_equals "0" "$RC" "one seen to do both: $OUT"
product
echo 'cmd|theme mix||write|Not made yet' >>"$WORK/p/lib/dot/data/commands.txt"
printf 'command: theme mix\tDotfiles.Dispatch.planned_command_runs_nothing\tx\t%s\n' "$TEST" >>"$LINES"
check --no-lean
assert_contains "1 no code yet" "$OUT" "a planned command is proved to run nothing"
assert_equals "0" "$RC" "and needs no more: $OUT"

test_start "proof_coverage_fails_for_an_option_without_a_form"
product
echo 'flag|theme list|json||' >>"$WORK/p/lib/dot/data/commands.txt"
printf 'option: theme list --json\tDotfiles.Forms.t\tx\t%s\n' "$TEST" >>"$LINES"
refuses "a form that is never run" "option: theme list --json: no row of forms.tsv, dry-runs.tsv, options.tsv or scenes.tsv is about it"
printf 'theme list\t--json\t\t{\tyes\tjson\tyes\tyes\t\t\n' >"$WORK/p/proofs/vectors/forms.tsv"
check --no-lean
assert_equals "0" "$RC" "one that is run: $OUT"

# A command that got its handler after its line was written kept the theorem
# that it runs nothing: eight did, and the check passed.
test_start "proof_coverage_fails_for_a_theorem_about_something_else"
product
sed '/^command: /s/command_runs_its_handler/planned_command_runs_nothing/' "$LINES" >"$LINES.new" && mv "$LINES.new" "$LINES"
refuses "a command with a handler" "command: theme list: the table says Dotfiles.Dispatch.command_runs_its_handler, the line Dotfiles.Dispatch.planned_command_runs_nothing"
product
echo 'flag|theme list|json||' >>"$WORK/p/lib/dot/data/commands.txt"
printf 'option: theme list --json\tDotfiles.Dispatch.declared_options_are_taken\tx\t%s\n' "$TEST" >>"$LINES"
echo 'option 1' >>"$WORK/p/proofs/ROUTING.txt"
check --no-lean
assert_equals "0" "$RC" "an option may name the stronger theorem: $OUT"

test_start "proof_coverage_fails_for_a_stale_figure"
product
printf '%s\n' '- **19 features have a theorem about a decision of their own**' \
  '- **1 commands have a contract**' '- **0 options and rows have a form**' '- **3 have one only about the way there**' \
  >"$WORK/p/proofs/README.md"
check --no-lean
assert_equals "0" "$RC" "the counted figures: $OUT"
printf '%s\n' '- **19 features have a theorem about a decision of their own**' \
  '- **1 commands have a contract**' '- **0 options and rows have a form**' '- **2 have one only about the way there**' \
  >"$WORK/p/proofs/README.md"
refuses "an old figure" 'proofs/README.md: says "**2 have one only", want "**3 have one only"'
check --no-lean --add
assert_equals "0" "$RC" "--add corrects it: $OUT"
assert_file_contains "$WORK/p/proofs/README.md" '**3 have one only about the way there**' "with the counts of the report"

test_start "proof_coverage_fails_for_a_line_about_nothing"
product
printf 'command: theme gone\tDotfiles.Dispatch.t\tx\t%s\n' "$TEST" >>"$LINES"
refuses "a feature that is gone" "no such feature: command: theme gone"
product
printf 'flag: dms\tDotfiles.Dispatch.t\tx\t%s\n' "$TEST" >>"$LINES"
refuses "a second line" "a line is there twice: flag: dms"
product
echo 'flag: other' >>"$LINES"
refuses "a line with a column missing" "want feature, theorems, vectors and test"

test_start "proof_coverage_fails_without_evidence"
product
: >"$WORK/p/proofs/vectors/x.tsv"
refuses "empty vectors" "no vectors x"
product
echo '# proof_replay x row' >"$WORK/p/$TEST"
refuses "a test that does not replay them" "does not replay x"
product
rm "$WORK/p/$TEST"
refuses "no test" "no test $TEST"
product
sed 's/^\(area: lock\).*Lock.t/\1	Dotfiles.Dispatch.t/' "$LINES" >"$LINES.new" && mv "$LINES.new" "$LINES"
refuses "an area with a routing theorem only" "only routing is proved for area: lock"

# Lean's answers, from a stand-in: the real ones come in `make proofs`.
test_start "proof_coverage_asks_lean_about_each_theorem"
product
mkdir -p "$WORK/bin"
cat >"$WORK/bin/lake" <<'EOF'
#!/bin/sh
cat >/dev/null
echo "'Dotfiles.Reads.t' does not depend on any axioms"
for t in t dispatch_domain command_runs_its_handler; do
  echo "'Dotfiles.Dispatch.$t' does not depend on any axioms"
done
printf '%s\n' "$SAYS"
exit "${LAKE_RC:-0}"
EOF
chmod +x "${WORK:?}/bin/lake"
export PATH="$WORK/bin:$PATH"
SAYS="'Dotfiles.Lock.t' depends on axioms: [propext,
 Quot.sound]" check
assert_equals "0" "$RC" "Lean's own axioms are fine: $OUT"
SAYS="'Dotfiles.Lock.t' depends on axioms: [propext, sorryAx]" check
assert_equals "1" "$RC" "an unfinished proof"
assert_contains "theorem Dotfiles.Lock.t: sorryAx" "$OUT" "is named"
SAYS="<stdin>:9:0: error: not a theorem" LAKE_RC=1 check
assert_equals "1" "$RC" "a theorem that is not there"
assert_contains "theorem Dotfiles.Lock.t: unknown to Lean" "$OUT" "is named"

test_start "proof_coverage_says_when_lean_is_missing"
rm "${WORK:?}/bin/lake"
PATH="$(dirname "$(command -v python3)")" check
assert_equals "1" "$RC" "it cannot vouch for the theorems"
assert_contains "Lean is not installed" "$OUT" "and says what is missing"
assert_not_contains "Traceback" "$OUT" "without a Python traceback"

# The other half of `make proof-check`: the table the theorems are about.
test_start "proof_table_check_fails_when_the_code_moved_on"
rm -rf "${WORK:?}/p"
mkdir -p "$WORK/p/lib/dot" "$WORK/p/defaults" "$WORK/p/install" "$WORK/p/proofs/Dotfiles"
cp -R "$REPO_ROOT/lib/dot/data" "$WORK/p/lib/dot/data"
cp -R "$REPO_ROOT/install/provision" "$WORK/p/install/provision"
cp "$REPO_ROOT/defaults/.chezmoidata.toml" "$WORK/p/defaults/"
cp "$REPO_ROOT/proofs/Dotfiles/Table.lean" "$WORK/p/proofs/Dotfiles/"
CHECK="$REPO_ROOT/tools/ci/gen_proof_table.py"
check --check
assert_equals "0" "$RC" "the committed table is what the code reads: $OUT"
echo 'cmd|theme zz|@theme zz|read|New' >>"$WORK/p/lib/dot/data/commands.txt"
check --check
assert_equals "1" "$RC" "a new command"
assert_contains "Table.lean is stale" "$OUT" "is named"
check
check --check
assert_equals "0" "$RC" "and written without --check"

print_summary
