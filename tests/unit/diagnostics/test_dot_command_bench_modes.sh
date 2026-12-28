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

BENCH="$REAL_ROOT/benches/dot_command_bench.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/bench-modes.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
FAKE="$WORK/repo"
mkdir -p "$FAKE/bin" "$FAKE/lib/dot/data" "$FAKE/benches" "$WORK/home"
printf 'apply|core\nstatus|core\n--help|meta\n' >"$FAKE/lib/dot/data/routes.txt"
printf 'dom|ai|x\n' >"$FAKE/lib/dot/data/commands.txt"
printf 'status-json|status --json\nbroken|broken now\n' >"$FAKE/benches/run-cases.txt"
cat >"$FAKE/bin/dot" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$WORK/calls"
{
  printf 'home=%s\nregistry=%s\n' "\$HOME" "\$DOTFILES_REGISTRY_URL"
  cat "\$HOME/.config/dotfiles/fleet.toml" "\${DOTFILES_REGISTRY_URL#file://}"
  command -v sudo
} >"$WORK/seen"
[[ "\$1" != broken ]]
STUB
NO_HF="$(host_path_without "$WORK/sys" hyperfine shasum)"

if [[ ! -e "$NO_HF/sha256sum" ]]; then # macOS: only shasum, under the other name
  printf '#!/bin/sh\nexec /usr/bin/shasum -a 256 "$@"\n' >"$NO_HF/sha256sum"
  chmod +x "${NO_HF:?}/sha256sum"
fi

# bench <args...>: sets OUT, ERR and RC; the portable timer is used
# and only sha256sum is there to hash with.
bench() {
  : >"$WORK/calls"
  RC=0
  env PATH="$NO_HF" HOME="$WORK/home" REPO_ROOT="$FAKE" DOT_BENCH_RUNS=1 \
    bash "$BENCH" "$@" >"$WORK/out" 2>"$WORK/err" </dev/null || RC=$?
  OUT="$(cat "$WORK/out")"
  ERR="$(cat "$WORK/err")"
}

test_start "bench_list_ids"
bench --list-ids
assert_equals "0|help:ai
help:apply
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
status --help" "$RC|$(cat "$WORK/calls")" "each command's --help is timed once"
assert_contains "mode       : help" "$OUT" "the mode is printed"
assert_contains "timer      : portable median-of-1" "$OUT" "the timer is printed"
assert_contains "3 cases benchmarked." "$OUT" "the count is printed"

test_start "bench_runs_in_a_throwaway_home"
seen="$(cat "$WORK/seen")"
box="$(sed -n 's/^home=//p' <<<"$seen")"
assert_not_equals "$WORK/home" "$box" "the caller's HOME is not used"
assert_contains "registry=file://$box/work/registry/index.json" "$seen" "the registry is a local file"
assert_contains 'ssh = "user@bench.local"' "$seen" "the fleet fixture is there"
assert_true "grep -qE '\"sha256\":\"[0-9a-f]{64}\"' '$WORK/seen'" "the registry names its archive's hash"
assert_contains "$box/bin/sudo" "$seen" "sudo is a stub"
assert_false "[[ -e '$box' ]]" "the sandbox is removed"

test_start "bench_full_writes_a_report"
bench --full --output "$WORK/report.json" --runs 2
assert_equals 0 "$RC" "the full sweep succeeds"
assert_contains "Wrote $WORK/report.json (5 cases)" "$OUT" "the report is announced"
if command -v jq >/dev/null 2>&1; then
  assert_equals "portable|2|full|5|broken now|-1" \
    "$(jq -r '[.tool, .runs, .mode, (.cases | length), .cases[4].argv, .cases[4].median_ms]
      | map(tostring) | join("|")' "$WORK/report.json" 2>/dev/null)" \
    "tool, runs, mode and cases, a failing command as -1"
fi

test_start "bench_budget"
bench --budget-ms 600000
assert_equals 0 "$RC" "under the budget"
printf '#!/bin/sh\nsleep 0.05\n' >"$FAKE/bin/dot"
bench --budget-ms 1
assert_equals 1 "$RC" "over the budget"
assert_contains "::error::3 case(s) exceeded the 1ms budget" "$ERR" "the count is reported"
assert_contains "(> 1ms)" "$ERR" "each slow case is reported"

print_summary
