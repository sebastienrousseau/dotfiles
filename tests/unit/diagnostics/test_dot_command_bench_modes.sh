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
printf '# a comment\n\nstatus-json|status --json|0\nbroken|broken now|0/3\n-|serve|runs on\nhelp:old||127\n' >"$FAKE/benches/run-cases.txt"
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
    DOTFILES_DIR="$WORK/home/real" ZDOTDIR="$WORK/home/zsh" \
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
    "$(jq -r '[.runs, .mode, (.cases | length), .cases[5].argv, (.cases[5].median_ms >= 0)]
      | map(tostring) | join("|")' "$WORK/report.json" 2>/dev/null)" \
    "runs, mode and cases, one that ends as expected with 3"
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

test_start "bench_budget"
bench --budget-ms 600000
assert_equals 0 "$RC" "under the budget"
printf '#!/bin/sh\nsleep 0.05\n' >"$FAKE/bin/dot"
bench --budget-ms 1
assert_equals 1 "$RC" "over the budget"
assert_contains "::error::3 case(s) exceeded the 1ms budget" "$ERR" "the count is reported"
assert_contains "(> 1ms)" "$ERR" "each slow case is reported"

test_start "bench_help_only_is_the_last_word"
bench --full --help-only
assert_contains "mode       : help" "$OUT" "it takes --full back"
assert_not_contains "invocations" "$OUT" "and runs no case"

# A clock that gives no time: a copy of the bench beside such a timing.sh.
test_start "bench_fails_without_a_clock"
trace_copy "$BENCH" "$FAKE/benches"
printf '_time_once() { printf "CLOCK_UNUSABLE x"; return 1; }\n_median() { echo 1; }\n' >"$FAKE/benches/timing.sh"
BENCH="$FAKE/benches/dot_command_bench.sh" bench
assert_equals 1 "$RC" "no time is not a pass"
assert_contains "::error::help:ai: dot ai --help: CLOCK_UNUSABLE x" "$ERR" "each case says why"

print_summary
