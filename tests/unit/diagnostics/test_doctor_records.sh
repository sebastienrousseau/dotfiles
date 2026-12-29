#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# `dot doctor snapshot list` and `dot doctor report show`
# (plugins/doctor/libexec/records.sh): what earlier runs left on disk, as
# text and as JSON, with nothing there, and with files that cannot be read.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

STATE="$SANDBOX_HOME/.local/state/dot"
days_ago() { date -u -d "-$1 days" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v"-$1d" +%Y-%m-%dT%H:%M:%SZ; }
record() { # TIME DOMAIN LEVEL EVENT DATA
  mkdir -p "$STATE/$2"
  printf '{"schema":"cli/log.v1","time":"%s","level":"%s","domain":"%s","event":"%s","command":"x","trace_id":"t","pid":1,"data":{%s}}\n' \
    "$1" "$3" "$2" "$4" "$5" >>"$STATE/$2/log.jsonl"
}
metric() { record "$1" "$2" info metric "\"name\":\"$3\",\"value\":\"$4\",\"unit\":\"$5\""; }

test_start "snapshots_none"
sandbox_dot doctor snapshot list
assert_equals "0" "$RC" "none is not an error"
assert_contains "dot doctor snapshot new" "$OUT" "it says how to take one"
sandbox_dot doctor snapshot
assert_equals "0" "$RC" "the object alone lists them"
sandbox_dot doctor snapshot list --json
assert_equals "valid" "$(sandbox_valid doctor-snapshots.v1.schema.json)" "an empty list is valid"
assert_dir_not_exists "$STATE/config/snapshots" "a read command creates nothing"

test_start "snapshots_listed"
sandbox_dot doctor snapshot new --baseline
sandbox_dot doctor snapshot new
printf 'not json' >"$STATE/config/snapshots/snapshot_20200101_000000.json"
sandbox_dot doctor snapshot list
assert_equals "0" "$RC" "exits 0"
assert_contains "baseline" "$OUT" "the baseline"
assert_contains "$(uname -s) $(uname -r)" "$OUT" "the system it was taken on"
assert_contains "unreadable" "$OUT" "a damaged file is named, not hidden"
sandbox_dot doctor snapshot list --json
assert_equals "valid" "$(sandbox_valid doctor-snapshots.v1.schema.json)" "valid"
assert_equals "baseline true 3 null" \
  "$(jq -r '"\(.snapshots[0].name) \(.snapshots[0].baseline) \(.snapshots | length) \(.snapshots[1].time)"' <<<"$OUT")" \
  "the baseline first, and the damaged one has no time"

test_start "report_with_nothing_recorded"
rm -rf "${STATE:?}"
sandbox_dot doctor report show
assert_equals "0" "$RC" "nothing recorded is not an error"
assert_contains "none recorded" "$OUT" "it says so"
assert_contains "0 applies, 0 rollbacks, 0 repairs, 0 errors" "$OUT" "and counts nothing"
sandbox_dot doctor report show --json
assert_equals "valid" "$(sandbox_valid doctor-report.v1.schema.json)" "valid"

test_start "report_counts_the_last_seven_days"
metric "$(days_ago 9)" doctor health_score 10 percent
metric "$(days_ago 5)" doctor health_score 82 percent
metric "$(days_ago 1)" doctor health_score 91 percent
metric "$(days_ago 2)" shell shell_startup_mean 41.5 ms
metric "$(days_ago 2)" shell broken fast ms
record "$(days_ago 3)" config info apply_start ""
record "$(days_ago 2)" config error apply_start ""
record "$(days_ago 8)" config info apply_start ""
for n in 1 2 3; do record "$(days_ago 1)" doctor info rollback_end ""; done
for n in 1 2 3 4; do record "$(days_ago 1)" doctor info heal_complete ""; done
sandbox_dot doctor report show --json
assert_equals "valid" "$(sandbox_valid doctor-report.v1.schema.json)" "valid"
assert_equals "health_score 82 91 2|shell_startup_mean 41.5 41.5 1" \
  "$(jq -r '[.metrics[] | "\(.name) \(.first) \(.last) \(.runs)"] | join("|")' <<<"$OUT")" \
  "first and last of the week, oldest record and a value that is no number left out"
assert_equals "2 3 4 1" "$(jq -r '.events | "\(.applies) \(.rollbacks) \(.repairs) \(.errors)"' <<<"$OUT")" "applies, rollbacks, repairs and errors of the week"
sandbox_dot doctor report
assert_equals "0" "$RC" "the object alone shows it"
assert_contains "health_score" "$OUT" "as a table"
assert_contains "2 applies" "$OUT" "with the counts"

test_start "arguments_refused"
sandbox_dot doctor report show extra
assert_equals "64" "$RC" "an argument it does not take is a usage error"
sandbox_dot doctor snapshot list --frob
assert_equals "64" "$RC" "and so is an option it does not have"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
