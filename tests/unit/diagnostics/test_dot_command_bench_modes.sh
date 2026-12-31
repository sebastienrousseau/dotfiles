#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034
# Behavioural test for the options of benches/dot_command_bench.sh, run
# against a small stand-in repository (REPO_ROOT) whose bin/dot records what
# it is asked and the HOME it sees.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

BENCH="$REAL_ROOT/benches/dot_command_bench.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/bench-modes.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FAKE="$WORK/repo"
mkdir -p "$FAKE/bin" "$FAKE/lib/dot/data" "$FAKE/benches" "$WORK/home"
printf 'apply|core\nstatus|core\n--help|meta\n' >"$FAKE/lib/dot/data/routes.txt"
printf 'dom|ai|x\ndom|old|x\n' >"$FAKE/lib/dot/data/commands.txt"
# table BUDGET: the cases, each with BUDGET ms on every system.
table() {
  printf '# a comment\n\nhelp:*||0|%s|%s\nstatus-json|status --json|0|%s|%s\nbroken|broken now|0/3|%s|%s\n-|serve|runs on\nhelp:old||127\n' \
    "$1" "$1" "$1" "$1" "$1" "$1" >"$FAKE/benches/run-cases.txt"
}
table 600000
cat >"$FAKE/bin/dot" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$WORK/calls"
{
  printf 'home=%s\nregistry=%s\n' "\$HOME" "\$DOTFILES_REGISTRY_URL"
  cat "\$HOME/.config/dotfiles/fleet.toml" "\${DOTFILES_REGISTRY_URL#file://}"
  command -v sudo
  printf 'dotfiles_dir=%s zdotdir=%s\n' "\${DOTFILES_DIR-unset}" "\${ZDOTDIR-unset}"
} >"$WORK/seen"
case "\$1" in
  broken) exit "\$(cat "$WORK/broken-status")" ;;
  old) echo "dot old was removed" && exit 127 ;;
esac
STUB
echo 3 >"$WORK/broken-status"
NO_SHASUM="$(host_path_without "$WORK/sys" shasum)"

if [[ ! -e "$NO_SHASUM/sha256sum" ]]; then # macOS: only shasum, under the other name
  printf '#!/bin/sh\nexec /usr/bin/shasum -a 256 "$@"\n' >"$NO_SHASUM/sha256sum"
  chmod +x "${NO_SHASUM:?}/sha256sum"
fi

# bench <args...>: sets OUT, ERR and RC; only sha256sum is there to hash with.
bench() {
  : >"$WORK/calls"
  RC=0
  env PATH="$NO_SHASUM" HOME="$WORK/home" REPO_ROOT="$FAKE" DOT_BENCH_RUNS=1 \
    DOTFILES_DIR="$WORK/home/real" ZDOTDIR="$WORK/home/zsh" PERF_CALIBRATION_REF_US="${REF:-999999}" \
    bash "$BENCH" "$@" >"$WORK/out" 2>"$WORK/err" </dev/null || RC=$?
  OUT="$(cat "$WORK/out")"
  ERR="$(cat "$WORK/err")"
}

test_start "bench_list_ids"
bench --list-ids
assert_equals "0|help:ai
help:apply
help:old
help:status
run:broken
run:status-json" "$RC|$OUT" "ids of both kinds, sorted, flag aliases left out"
assert_empty "$(cat "$WORK/calls")" "listing runs nothing"

test_start "bench_help_and_unknown_option"
bench --help
assert_equals 0 "$RC" "--help succeeds"
assert_contains "benches/dot_command_bench.sh --list-ids" "$OUT" "--help prints the header"
bench --nope
assert_equals 2 "$RC" "an unknown option is refused"
assert_contains "Unknown option: --nope" "$ERR" "and named on stderr"
assert_empty "$OUT" "with nothing on stdout"

test_start "bench_help_sweep_only_by_default"
bench
assert_equals "0|ai --help
apply --help
old --help
status --help" "$RC|$(cat "$WORK/calls")" "each command's --help is timed once"
assert_contains "mode       : help" "$OUT" "the mode is printed"
assert_contains "4 cases benchmarked." "$OUT" "the count is printed"

test_start "bench_runs_in_a_throwaway_home"
seen="$(cat "$WORK/seen")"
box="$(sed -n 's/^home=//p' <<<"$seen")"
assert_not_equals "$WORK/home" "$box" "the caller's HOME is not used"
assert_contains "registry=file://$box/work/registry/index.json" "$seen" "the registry is a local file"
assert_contains 'ssh = "user@bench.local"' "$seen" "the fleet fixture is there"
assert_true "grep -qE '\"sha256\":\"[0-9a-f]{64}\"' '$WORK/seen'" "the registry names its archive's hash"
assert_contains "dotfiles_dir=unset zdotdir=unset" "$seen" "nothing points at the caller's own files"
assert_contains "$box/bin/sudo" "$seen" "sudo is a stub"
assert_false "[[ -e '$box' ]]" "the sandbox is removed"

test_start "bench_full_writes_a_report"
bench --full --output "$WORK/report.json" --runs 2
assert_equals 0 "$RC" "the full sweep succeeds"
assert_contains "Wrote $WORK/report.json (6 cases)" "$OUT" "the report is announced"
if command -v jq >/dev/null 2>&1; then
  assert_equals "2|full|6|broken now|true" \
    "$(jq -r '[.runs, .mode, (.cases | length), .cases[5].argv,
      (.cases[5] | .median_ms >= .fastest_ms and .budget_ms == 600000)]
      | map(tostring) | join("|")' "$WORK/report.json" 2>/dev/null)" \
    "runs, mode and cases, one that ends as expected with 3, with its times and budget"
fi

test_start "bench_relative_output_is_kept"
mkdir -p "$WORK/here"
(cd "$WORK/here" && bench --output rel.json)
assert_file_exists "$WORK/here/rel.json" "a relative path is the caller's, not the sandbox's"

test_start "bench_fails_on_an_unexpected_status"
echo 127 >"$WORK/broken-status"
bench --full --output "$WORK/red.json"
echo 3 >"$WORK/broken-status"
assert_equals 1 "$RC" "the run fails"
assert_contains "::error::run:broken: dot broken now: exit 127, expected 0/3" "$ERR" "the case is named with both statuses"
assert_contains "::error::1 case(s) did not end as benches/run-cases.txt expects" "$ERR" "and counted"
assert_not_contains '"id":"run:broken"' "$(cat "$WORK/red.json")" "no time is recorded for it"
assert_contains '"id":"run:status-json"' "$(cat "$WORK/red.json")" "the others are"
printf 'dom|ai|x\n' >"$FAKE/lib/dot/data/commands.txt"

# dot_takes SECONDS [CALLS]: a dot that sleeps, on its first CALLS calls only.
dot_takes() {
  : >"$WORK/slow-calls"
  printf '#!/bin/sh\necho x >>"%s"\n[ "$(wc -l <"%s")" -gt %s ] || sleep %s\n' \
    "$WORK/slow-calls" "$WORK/slow-calls" "${2:-999}" "$1" >"$FAKE/bin/dot"
}

printf 'apply|core\n' >"$FAKE/lib/dot/data/routes.txt"
: >"$FAKE/lib/dot/data/commands.txt"
table 250
dot_takes 0.3
bench
assert_equals 1 "$RC" "a case over its budget fails the run"
assert_true "grep -qE '^::error::help:apply: dot apply --help: [0-9]+ms, over its budget of 250ms; then [0-9]+ms, with 250ms allowed at 1.00x; then [0-9]+ms, with 250ms allowed at 1.00x$' '$WORK/err'" \
  "named with its time, its budget, and the two later looks"
assert_contains "::error::1 case(s) are over their budget in benches/run-cases.txt" "$ERR" "and counted"

# From here a run may stall for most of a second, as on a busy Mac, and still
# be told from one that is too slow.
test_start "bench_a_slow_spell_is_not_a_slow_command"
table 1000
dot_takes 1.1 1
bench
assert_equals 0 "$RC" "over the budget once only: $ERR"
assert_contains "over once, then" "$OUT" "it is said"

# A bash that needs 1.35 s for the reference workload: 45 ms a start.
mkdir -p "${WORK:?}/slow"
printf '#!/bin/sh\ncase "$1" in */calibration.sh) exec sleep 1.35 ;; esac\nexec "%s" "$@"\n' \
  "$(type -P bash)" >"${WORK:?}/slow/bash"
chmod +x "${WORK:?}/slow/bash"
FAST_PATH="$NO_SHASUM"

test_start "bench_budget_follows_the_machine"
NO_SHASUM="$WORK/slow:$FAST_PATH"
dot_takes 1.1
REF=18000 bench
assert_equals 0 "$RC" "2.5 times slower than usual, so 2.5 times the budget: $ERR"
assert_contains "over once, then" "$OUT" "which it needs"
REF=10000 bench
assert_equals 1 "$RC" "but not at more than 4 times"
assert_contains "this machine is too slow to judge it" "$ERR" "and says so"
NO_SHASUM="$FAST_PATH"
table 250

test_start "runner_factor_is_never_under_one"
source "$REAL_ROOT/benches/timing.sh"
assert_equals "200" "$(_runner_pct 108 1800)" "30 starts in 108 ms, where 54 is usual"
assert_equals "100" "$(_runner_pct 20 1800)" "a faster machine gets no smaller budget"
assert_false "_too_slow_to_judge 400" "four times slower can still be judged"
assert_true "_too_slow_to_judge 401" "and more cannot"

test_start "bench_a_second_look_that_breaks_fails"
printf '#!/bin/sh\n[ -e "%s" ] && exit 9\n: >"%s"\nsleep 0.3\n' "$WORK/again" "$WORK/again" >"$FAKE/bin/dot"
bench
assert_equals 1 "$RC" "a case that fails the second time is no pass"
assert_contains "exit 9, expected 0" "$ERR" "with its status"

test_start "bench_help_only_is_the_last_word"
bench --full --help-only
assert_contains "mode       : help" "$OUT" "it takes --full back"
assert_not_contains "invocations" "$OUT" "and runs no case"

# What changes something: a dot that says where it ran, and leaves a trace in
# its home and in its repository.
printf 'do-tool-set|tool set|0|600000|600000\n' >"$FAKE/benches/run-cases.txt"
printf 'help:*||0|600000|600000\n' >>"$FAKE/benches/run-cases.txt"
cat >"$FAKE/bin/dot" <<STUB
#!/usr/bin/env bash
[[ "\$1" == tool ]] || exit 0
{
  [[ ! -e "\$HOME/trace" ]] && echo "a home as new" && : >"\$HOME/trace"
  [[ "\$PWD" == "\$HOME/work" && "\$TMPDIR" == "\$HOME/"* ]] && echo "working in it"
  [[ "\$CHEZMOI_SOURCE_DIR" != "$FAKE" ]] && : >"\$CHEZMOI_SOURCE_DIR/bin/trace" && echo "a copy of the repository"
  mise install && [[ "\$(mise --version)" == 1.0.0 ]] && echo "a mise that does nothing"
  command -v unknown-program || echo "no other program"
} >>"$WORK/changing" 2>&1
STUB
mkdir -p "${WORK:?}/more"
printf '#!/bin/sh\nexit 0\n' >"${WORK:?}/more/unknown-program"
chmod +x "${WORK:?}/more/unknown-program"

test_start "bench_each_run_of_a_change_starts_as_new"
NO_SHASUM="$WORK/more:$FAST_PATH"
bench --full --runs 2
NO_SHASUM="$FAST_PATH"
once="a home as new
working in it
a copy of the repository
a mise that does nothing
no other program"
assert_equals "$once
$once" "$(cat "$WORK/changing")" "both runs are in a home, a repository and with programs of their own"
assert_equals 0 "$RC" "and the case is timed: $ERR"
assert_false "[[ -e '$FAKE/bin/trace' ]]" "the repository itself is as it was"

test_start "bench_a_change_without_what_it_needs_fails"
printf 'help:*||0|600000|600000\ndo-agent-delegate-run|tool set|0|600000|600000\n' >"$FAKE/benches/run-cases.txt"
bench --full
assert_equals 1 "$RC" "it is no fast run"
assert_contains "dot tool set: what it needs could not be made" "$ERR" "and says why"

# A clock that gives no time: a copy of the bench beside such a timing.sh.
test_start "bench_fails_without_a_clock"
trace_copy "$BENCH" "$FAKE/benches"
cp "$REAL_ROOT/benches/changing-cases.sh" "$FAKE/benches/"
printf '_time_once() { printf "CLOCK_UNUSABLE x"; return 1; }\n_median() { echo 1; }\n_write_calibration_workload() { :; }\n' >"$FAKE/benches/timing.sh"
BENCH="$FAKE/benches/dot_command_bench.sh" bench
assert_equals 1 "$RC" "no time is not a pass"
assert_contains "::error::help:apply: dot apply --help: CLOCK_UNUSABLE x" "$ERR" "each case says why"

print_summary
