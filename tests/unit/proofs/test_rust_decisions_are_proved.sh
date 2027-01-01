#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The decisions of the Rust programs are proved by Anneal, which is alpha and
# not everywhere (tools/ci/anneal.sh). What holds without it: no function is
# without a proof or a reason, every fault that a proof has to notice still
# fits the program, and the script reports what the tool says, not more. The
# tool is a stand-in here, so nothing in this file proves anything.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
AI=defaults/dot_local/share/dot-ai/src/decide.rs
UI=defaults/dot_local/share/dot-ui/src/decide.rs

# A copy of all that the script reads, to change.
fresh() {
  rm -rf "${WORK:?}/repo"
  mkdir -p "$WORK/repo/tools/ci" "$WORK/repo/proofs" "$WORK/repo/${AI%/*}" "$WORK/repo/${UI%/*}"
  cp "$REPO_ROOT/tools/ci/anneal.sh" "$WORK/repo/tools/ci/"
  cp -R "$REPO_ROOT/proofs/anneal" "$WORK/repo/proofs/"
  cp "$REPO_ROOT/$AI" "$WORK/repo/$AI"
  cp "$REPO_ROOT/$UI" "$WORK/repo/$UI"
}

# run <root> [argument...]: the script; its exit code in $RC, its words in $OUT.
run() {
  local root="$1"
  shift
  RC=0
  OUT="$(PATH="$WORK/tool:/usr/bin:/bin" bash "$root/tools/ci/anneal.sh" "$@" 2>&1)" || RC=$?
}

# A stand-in for the tool: it accepts the program as it is. With faults in it,
# it reports an error in each theorem, or outside of all when BLIND is set.
stand_in() {
  mkdir -p "$WORK/tool"
  cat >"$WORK/tool/cargo-anneal" <<'SH'
#!/usr/bin/env bash
[[ "$2" == --version ]] && echo "cargo-anneal ${SAYS:-0.2.0-alpha.19}" && exit 0
folder="${4%/*}"
[[ "$2 $3" == "verify --request" && -s "$folder/Spec.lean" ]] || exit 2
# A round of faults has a folder with its number.
if [[ ! "$folder" =~ -[0-9]+$ ]]; then
  [[ -n "${REFUSES:-}" ]] && echo "Proof.lean:1:1: error" && exit 1
  [[ "$*" == *--fast-check* ]] && exit 3
  exit 0
fi
[[ -n "${ACCEPTS:-}" ]] && exit "$ACCEPTS"
[[ -n "${STOPS:-}" ]] && echo "no memory left" && exit 2
[[ -n "${BLIND:-}" ]] && echo "  Diagnostic : Proof.lean:1:1: error:" && exit 1
grep -n '^theorem' "$folder/Proof.lean" | cut -d: -f1 |
  sed 's/.*/  Diagnostic : Proof.lean:&:3: error:/'
exit 1
SH
  chmod +x "${WORK:?}/tool/cargo-anneal"
}

test_start "every_function_is_proved_or_has_a_reason"
run "$REPO_ROOT" --check
assert_equals "0" "$RC" "no function is without either: $OUT"

test_start "a_new_function_is_noticed"
fresh
printf 'pub const fn is_new(state: u8) -> bool {\n    state == 1\n}\n' >>"$WORK/repo/$AI"
run "$WORK/repo" --check
assert_equals "1" "$RC" "the check fails"
assert_contains "is_new is neither proved nor in not-proved.tsv" "$OUT" "and names it"

test_start "a_function_that_is_gone_is_noticed"
fresh
sed 's/pub const fn verdict(/pub const fn sentence(/' "$REPO_ROOT/$AI" >"$WORK/repo/$AI"
run "$WORK/repo" --check
assert_equals "1" "$RC" "the check fails"
assert_contains "there is no function verdict" "$OUT" "and names it"

# As when asks_around got a third argument and its claim kept two. One unit
# writes its claims as entries, the other as a list of what the program meets.
test_start "a_claim_about_other_arguments_is_noticed"
fresh
sed 's/fn asks_around(/fn asks_around(extra: bool, /; s/fn percent(/fn percent(extra: u64, /' \
  "$REPO_ROOT/$AI" >"$WORK/repo/$AI"
run "$WORK/repo" --check
assert_equals "1" "$RC" "the check fails"
assert_contains "ai-state: asks_around takes 4 arguments, its claim 3" "$OUT" "and names it"
assert_contains "ai-numbers: percent takes 3 arguments, its claim 2" "$OUT" "in both ways of writing"

test_start "a_proof_without_a_fault_is_noticed"
fresh
sed $'/\tis_read\t/d' "$REPO_ROOT/proofs/anneal/ai-decisions/wrong.tsv" \
  >"$WORK/repo/proofs/anneal/ai-decisions/wrong.tsv"
run "$WORK/repo" --check
assert_equals "1" "$RC" "the check fails"
assert_contains "no fault shows that the proof of is_read says something" "$OUT" "and names it"

test_start "a_reason_beside_a_proof_is_noticed"
fresh
printf '%s\tverdict\tnone\n' "$AI" >>"$WORK/repo/proofs/anneal/not-proved.tsv"
run "$WORK/repo" --check
assert_equals "1" "$RC" "the check fails"
assert_contains "verdict is proved: take it out" "$OUT" "and names it"

test_start "without_the_tool_it_says_so"
run "$REPO_ROOT"
assert_equals "3" "$RC" "it is no success"
assert_contains "is not installed; nothing was proved" "$OUT" "and says so"

stand_in

test_start "another_version_proves_nothing"
SAYS=0.3.0 run "$REPO_ROOT"
assert_equals "3" "$RC" "it is no success"
assert_contains "found 'cargo-anneal 0.3.0'; nothing was proved" "$OUT" "and says which it found"

test_start "it_says_what_was_proved"
run "$REPO_ROOT"
assert_equals "0" "$RC" "every unit passes: $OUT"
assert_contains "ok   ai-decisions: proved: passes_unasked" "$OUT" "and names the functions"

test_start "the_quick_check_says_that_it_is_no_proof"
run "$REPO_ROOT" --fast ai-layout
assert_equals "0" "$RC" "its status 3 is what it says when all is well"
assert_contains "ok   ai-layout: quick check, no proof: rank" "$OUT" "and it claims no more"
assert_not_contains "proved:" "$OUT" "nowhere"

test_start "a_refused_proof_fails"
REFUSES=1 run "$REPO_ROOT" ai-layout
assert_equals "1" "$RC" "the script fails"
assert_contains "FAIL ai-layout" "$OUT" "and names the unit"

# This puts every fault into the program as it is today: one that no longer
# fits stops the script.
test_start "every_fault_still_fits_the_program"
run "$REPO_ROOT" --wrong
assert_equals "0" "$RC" "each one is put in and noticed: $OUT"

test_start "a_fault_that_is_not_noticed_fails"
BLIND=1 run "$REPO_ROOT" --wrong ai-layout
assert_equals "1" "$RC" "the script fails"
assert_contains "a fault in rank is not noticed" "$OUT" "and names the function"

test_start "a_tool_that_stops_is_not_a_fault_unnoticed"
STOPS=1 run "$REPO_ROOT" --wrong ai-layout
assert_equals "1" "$RC" "the script fails"
assert_contains "no memory left" "$OUT" "it shows what the tool said"
assert_contains "round 1 was not judged" "$OUT" "and says that this round tells nothing"
assert_not_contains "is not noticed" "$OUT" "and blames no proof"

test_start "a_program_with_faults_must_not_pass"
for status in 0 3; do
  ACCEPTS=$status run "$REPO_ROOT" --wrong ai-layout
  assert_equals "1" "$RC" "the script fails when the tool ends with $status"
  assert_contains "ai-layout: round 1 has faults and passed" "$OUT" "and names the round"
done

test_start "a_fault_that_does_not_fit_is_reported"
fresh
sed 's/ours > theirs/theirs < ours/' "$REPO_ROOT/$AI" >"$WORK/repo/$AI"
run "$WORK/repo" --wrong ai-layout
assert_not_equals "0" "$RC" "the script fails"
assert_contains "later does not hold this once" "$OUT" "and says where"

test_start "the_prover_explains_its_words"
run "$REPO_ROOT" --help
assert_equals "0" "$RC" "asking is no fault"
assert_equals "Prove the decisions of the Rust programs with Google's Anneal, from the MIR" \
  "$(head -n 1 <<<"$OUT")" "it begins with what it is for"
assert_contains "without the tool" "$(tail -n 1 <<<"$OUT" | sed 's/^ */ /')" "and ends with its last word"
long="$OUT"
run "$REPO_ROOT" -h
assert_equals "0|$long" "$RC|$OUT" "the short form says the same"

test_start "an_unknown_word_is_refused"
run "$REPO_ROOT" --all
assert_equals "2" "$RC" "an option that does not exist"
run "$REPO_ROOT" no-such-unit
assert_equals "2" "$RC" "a unit that does not exist"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
