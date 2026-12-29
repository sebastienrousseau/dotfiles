#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# perf-cost-ab.py (instructions and memory against another tree), perf-ab.py
# measure (one command against its target) and perf-history.py (the record).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/perf-cost.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

run() {
  RC=0
  OUT="$("$@" 2>&1)" || RC=$?
}

# Two trees whose dot does nothing, and stand-ins for valgrind and GNU time that
# report the numbers written in the tree they are given.
mkdir -p "$WORK/stub"
for tree in base head; do
  mkdir -p "$WORK/$tree/bin"
  printf 'exit "${DOT_FAKE_EXIT:-0}"\n' >"$WORK/$tree/bin/dot"
  echo 1000000 >"$WORK/$tree/instructions"
  echo 8000 >"$WORK/$tree/memory"
done
cat >"$WORK/stub/valgrind" <<'EOF2'
#!/usr/bin/env bash
for a in "$@"; do
  case "$a" in
    --log-file=*) log="${a#--log-file=}" ;;
    */bin/dot) tree="${a%/bin/dot}" ;;
  esac
done
[[ ! -e "$tree/crash" ]] || exit 132
n="$(cat "$tree/instructions")"
# Two processes: the counts of all of them add up.
printf '==1== I refs:      %s\n' "$((n - 1))" >"${log/\%p/1}"
printf '==2== I   refs:      1\n' >"${log/\%p/2}"
EOF2
cat >"$WORK/stub/time" <<'EOF2'
#!/usr/bin/env bash
[[ "$1 $2 $3" == "-f %M -o" ]] || exit 2
for a in "$@"; do case "$a" in */bin/dot) tree="${a%/bin/dot}" ;; esac done
n=1
[[ ! -e "$tree/unsteady" ]] || {
  n="$(($(cat "$tree/unsteady") + 1))"
  echo "$n" >"$tree/unsteady"
}
# Unsteady: every fifth run reports 10% less, and every fifth 10% more.
case $((n % 5)) in
  2) awk '{ print int($1 * 0.9) }' "$tree/memory" >"$4" ;;
  3) awk '{ print int($1 * 1.1) }' "$tree/memory" >"$4" ;;
  *) cat "$tree/memory" >"$4" ;;
esac
EOF2
chmod +x "$WORK/stub/valgrind" "$WORK/stub/time"
export GNU_TIME="$WORK/stub/time"
cost() { PATH="$WORK/stub:$PATH" run python3 "$REPO_ROOT/tools/ci/perf-cost-ab.py" "$WORK/base" "$WORK/head" "$@"; }

test_start "cost_within_five_percent_passes"
echo 1050000 >"$WORK/head/instructions"
echo 8400 >"$WORK/head/memory"
cost -- --version
assert_equals "0" "$RC" "5% more is the limit, not over it"
assert_contains "ok dot --version: instructions 1,000,000 -> 1,050,000 (+5.0%, limit +5%)" "$OUT" "every process counts"

# The lowest of three runs once failed a change that cost nothing.
test_start "one_low_reading_is_not_an_increase"
echo 8000 >"$WORK/head/memory"
echo 0 >"$WORK/base/unsteady"
cost -- --version
assert_equals "0" "$RC" "the middle reading counts"
assert_contains "peak memory (KiB) 8,000 -> 8,000 (+0.0%" "$OUT" "not the lowest or the highest"
rm -f "$WORK/base/unsteady"
echo 8400 >"$WORK/head/memory"

test_start "cost_over_five_percent_fails"
echo 1060000 >"$WORK/head/instructions"
cost -- --version
assert_equals "1" "$RC" "6% more instructions fails"
assert_contains "FAIL dot --version: instructions" "$OUT" "and is named"
assert_contains "ok dot --version: peak memory (KiB) 8,000 -> 8,400" "$OUT" "memory is judged apart"
echo 1000000 >"$WORK/head/instructions"
echo 9000 >"$WORK/head/memory"
cost -- --version
assert_equals "1" "$RC" "so does more memory"
assert_contains "FAIL dot --version: peak memory" "$OUT" "and is named"
cost --max-pct 15 -- --version
assert_equals "0" "$RC" "--max-pct moves the limit"

test_start "a_cost_that_was_not_measured_is_not_a_pass"
touch "$WORK/head/crash"
cost -- --version
assert_equals "2" "$RC" "valgrind died"
assert_contains "valgrind exited 132" "$OUT" "and says so"
rm "$WORK/head/crash"
echo 8000 >"$WORK/head/memory"
export DOT_FAKE_EXIT=3
cost -- --version
unset DOT_FAKE_EXIT
assert_equals "0" "$RC" "variables of the caller do not reach dot"
echo 0 >"$WORK/base/instructions"
printf 'exit 3\n' >"$WORK/head/bin/dot"
cost -- --version
assert_equals "2" "$RC" "a command that fails has no cost"
assert_contains "dot --version exited 3" "$OUT" "and says which"

test_start "measure_holds_one_command_to_its_target"
measure() { run python3 "$REPO_ROOT/tools/ci/perf-ab.py" measure --name idle_ms --iters 5 "$@"; }
export PERF_CALIBRATION_REF_US=1000000 # however busy this machine is
measure --cmd true --max-ms 5000
assert_equals "0" "$RC" "under the target"
assert_equals "true" "$(jq -c '.idle_ms > 0 and (.idle_ms_ci95 | length == 2 and .[0] <= .[1])' <<<"$(sed -n '/^{/p' <<<"$OUT")")" "with a median and an interval"
PERF_CALIBRATION_REF_US=1 measure --cmd true --max-ms 5000
assert_equals 1 "$RC" "a machine far slower than the reference is not judged"
assert_contains "too slow to judge" "$OUT" "and it says so"
measure --cmd "test \$HOME = '\$HOME'" --max-ms 5000
assert_equals 0 "$RC" "the command is started directly: no bash read it"
measure --cmd 'sleep 0.05' --max-ms 20
assert_equals "1" "$RC" "over it"
assert_contains "(target 20 ms, here " "$OUT" "and says by how much"

test_start "a_slow_spell_is_measured_again_and_a_slow_command_still_fails"
measure --cmd 'sleep 0.05' --max-ms 20 --rounds 3 --pause 0
assert_equals "1" "$RC" "slow in every round"
assert_equals "2" "$(grep -c '; round [23] of 3$' <<<"$OUT")" "after two more"
# Slow for its first six starts: the warm-up and the first round.
printf '#!/bin/sh\necho x >>"%s"\n[ "$(wc -l <"%s")" -gt 6 ] || sleep 0.05\n' "$WORK/starts" "$WORK/starts" >"$WORK/spell"
chmod +x "${WORK:?}/spell"
measure --cmd "$WORK/spell" --max-ms 40 --rounds 3 --pause 0
assert_equals "0" "$RC" "slow in the first round only: $OUT"
assert_equals "1" "$(grep -c '^{' <<<"$OUT")" "and one set of figures is kept, that of the last"

unset PERF_CALIBRATION_REF_US

test_start "history_keeps_one_line_a_run"
echo '{"iters": 30, "prompt_ms": 20, "prompt_ms_ci95": [19, 21]}' >"$WORK/a.json"
echo '{"version_ms": 4}' >"$WORK/b.json"
history() { run python3 "$REPO_ROOT/tools/ci/perf-history.py" "$WORK/h.jsonl" "$@"; }
history --commit aaaaaaaaaa --date 2026-12-20 "$WORK/a.json"
history --commit bbbbbbbbbb --date 2026-12-27 "$WORK/a.json" "$WORK/b.json"
assert_contains "| Date | Commit | prompt_ms | version_ms |" "$OUT" "the table has a column per metric"
assert_contains "| 2026-12-20 | aaaaaaaa | 20 (19 to 21) |  |" "$OUT" "an older run without a metric leaves it empty"
assert_contains "| 2026-12-27 | bbbbbbbb | 20 (19 to 21) | 4 (? to ?) |" "$OUT" "and the new run is last"
history --commit bbbbbbbbbb --date 2026-12-27 "$WORK/a.json"
assert_equals "2" "$(wc -l <"$WORK/h.jsonl" | tr -d ' ')" "the same commit and day is not counted twice"

print_summary
