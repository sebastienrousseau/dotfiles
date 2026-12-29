#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# install/migrate/migrate-state-to-domains.sh and its rollback, end to end
# in a sandbox XDG_STATE_HOME: where each legacy entry lands, merges into a
# domain directory that exists, what it leaves behind and why, the marker,
# and that the rollback puts back what the migration moved.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

MIGRATE="$REPO_ROOT/install/migrate/migrate-state-to-domains.sh"
ROLLBACK="$REPO_ROOT/scripts/ops/rollback.sh" # what dot doctor rollback runs
WORK="$(mktemp -d)"
SLEEPER=""
trap '[[ -z "$SLEEPER" ]] || kill "$SLEEPER" 2>/dev/null; rm -rf "$WORK"' EXIT
N=0

# fresh: a new sandbox; S is its XDG_STATE_HOME, O the legacy dir.
fresh() {
  N=$((N + 1))
  S="$WORK/s$N"
  O="$S/dotfiles"
  mkdir -p "$O"
}

# run SCRIPT ARGS...: set OUT (stdout and stderr) and RC.
run() {
  RC=0
  OUT="$(XDG_STATE_HOME="$S" HOME="$WORK/home" bash "$@" 2>&1)" || RC=$?
}

test_start "every_known_entry_moves_to_its_domain"
fresh
mkdir -p "$O/checkpoints" "$O/snapshots/20260101" "$O/update" "$O/attestations" \
  "$O/fleet" "$O/ai-serve" "$O/registry" "$O/orphans.d" "$O/v0_2_503-migration"
for f in eval-timings.jsonl debug.log audit-bypass.log security-audit.log rollback.log \
  heal.log orphans icloud-symlinks.log dot.log metrics.jsonl agent-sessions.jsonl; do
  echo "$f" >"$O/$f"
done
echo cp >"$O/checkpoints/a.json"
echo t >"$O/ai-serve/gateway.token"
echo e >"$O/fleet/events.jsonl"
echo s >"$O/update/last.status"
run "$MIGRATE"
assert_equals "0|" "$RC|$OUT" "a clean migration exits 0 and prints nothing"
for pair in agent/checkpoints/a.json config/snapshots/20260101 config/update/last.status \
  attest/attestations fleet/events.jsonl ai/serve/gateway.token cli/registry \
  shell/eval-timings.jsonl shell/debug.log security/audit-bypass.log \
  security/security-audit.log doctor/rollback.log doctor/heal.log doctor/orphans \
  system/icloud-symlinks.log cli/legacy/dot.log cli/legacy/metrics.jsonl \
  cli/legacy/agent-sessions.jsonl; do
  assert_true "[[ -e '$S/dot/$pair' ]]" "dot/$pair"
done
assert_equals "eval-timings.jsonl" "$(cat "$S/dot/shell/eval-timings.jsonl")" "contents travel"
assert_equals "orphans.d v0_2_503-migration" "$(ls "$O" | tr '\n' ' ' | sed 's/ $//')" \
  "only the unknown entry and the 0.2.503 marker stay"
assert_true "[[ -f '$S/dot/cli/migrations/state-domains.done' ]]" "the run is marked done"
assert_equals "700" "$(stat -c %a "$S/dot/security" 2>/dev/null || stat -f %Lp "$S/dot/security")" \
  "a domain dir it makes is private"

test_start "a_second_run_does_nothing"
echo late >"$O/eval-timings.jsonl"
run "$MIGRATE"
assert_equals "0|late" "$RC|$(cat "$O/eval-timings.jsonl")" "the marker stops a second run"

test_start "an_existing_domain_dir_is_merged_and_a_clash_is_superseded"
fresh
mkdir -p "$O/fleet" "$S/dot/fleet"
echo old-events >"$O/fleet/events.jsonl"
echo old-drift >"$O/fleet/drift-history.jsonl"
echo new-log >"$S/dot/fleet/log.jsonl"
echo new-drift >"$S/dot/fleet/drift-history.jsonl"
run "$MIGRATE"
SUP="$S/dot/cli/migrations/superseded"
assert_equals "0" "$RC" "a clash does not stop the migration"
assert_contains "superseded $O/fleet/drift-history.jsonl: kept $S/dot/fleet/drift-history.jsonl" "$OUT" \
  "and names both sides"
assert_equals "old-events|new-log|new-drift|old-drift" \
  "$(cat "$S/dot/fleet/events.jsonl")|$(cat "$S/dot/fleet/log.jsonl")|$(cat "$S/dot/fleet/drift-history.jsonl")|$(cat "$SUP/fleet/drift-history.jsonl")" \
  "the free name moves, the new file is kept, the old one is set aside"
assert_false "[[ -e '$O/fleet' ]]" "the emptied old dir is gone"
assert_true "[[ -e '$S/dot/cli/migrations/state-domains.done' ]]" "and the run is done"

test_start "a_merged_dir_with_no_clash_is_removed"
fresh
mkdir -p "$O/fleet" "$S/dot/fleet"
echo e >"$O/fleet/events.jsonl"
run "$MIGRATE"
assert_equals "0|e" "$RC|$(cat "$S/dot/fleet/events.jsonl")" "every entry moved"
assert_false "[[ -e '$O/fleet' ]]" "and the emptied old dir is gone"

test_start "a_dir_whose_new_name_is_a_file_is_superseded_whole"
fresh
mkdir -p "$O/orphans" "$S/dot/doctor"
echo o >"$O/orphans/one"
echo f >"$S/dot/doctor/orphans"
run "$MIGRATE"
assert_equals "0" "$RC" "it does not stop the migration"
assert_equals "o|f" "$(cat "$S/dot/cli/migrations/superseded/orphans/one")|$(cat "$S/dot/doctor/orphans")" \
  "set aside as a whole, not merged into the file"

test_start "a_log_whose_new_file_exists_is_prepended"
fresh
mkdir -p "$S/dot/shell"
printf 'a\nb\n' >"$O/eval-timings.jsonl"
printf 'c\n' >"$S/dot/shell/eval-timings.jsonl"
run "$MIGRATE"
assert_equals "0|a b c" "$RC|$(tr '\n' ' ' <"$S/dot/shell/eval-timings.jsonl" | sed 's/ $//')" \
  "old lines first, then the new"
assert_false "[[ -e '$O/eval-timings.jsonl' ]]" "the old file is gone"

test_start "a_file_whose_new_name_exists_is_superseded"
fresh
mkdir -p "$S/dot/doctor"
echo old >"$O/orphans"
echo new >"$S/dot/doctor/orphans"
run "$MIGRATE"
assert_equals "0|old|new" "$RC|$(cat "$S/dot/cli/migrations/superseded/orphans")|$(cat "$S/dot/doctor/orphans")" \
  "an orphans list is not a log: the new one is kept, the old one set aside"
assert_false "[[ -e '$O/orphans' ]]" "and the old name is free"

test_start "a_superseded_name_that_is_taken_is_left"
fresh
mkdir -p "$S/dot/doctor" "$S/dot/cli/migrations/superseded"
echo old >"$O/orphans"
echo new >"$S/dot/doctor/orphans"
echo earlier >"$S/dot/cli/migrations/superseded/orphans"
run "$MIGRATE"
assert_equals "3|old|earlier" "$RC|$(cat "$O/orphans")|$(cat "$S/dot/cli/migrations/superseded/orphans")" \
  "nothing is overwritten, not even an old copy"
assert_contains "left $O/orphans" "$OUT" "and it says so"

test_start "every_directory_it_makes_is_private"
fresh
echo d >"$O/dot.log"
(umask 022 && run "$MIGRATE")
for d in dot dot/cli dot/cli/migrations dot/cli/legacy; do
  assert_equals "drwx------" "$(ls -ld "$S/$d" | cut -c1-10)" "$d is 0700"
done

test_start "a_merged_log_keeps_its_permissions"
fresh
mkdir -p "$S/dot/security"
echo old >"$O/security-audit.log"
echo new >"$S/dot/security/security-audit.log"
chmod 0600 "$S/dot/security/security-audit.log"
run "$MIGRATE"
assert_equals "0|-rw-------" "$RC|$(ls -l "$S/dot/security/security-audit.log" | cut -c1-10)" \
  "a private log stays private"

test_start "a_move_that_fails_is_left_and_the_rest_moves"
fresh
mkdir -p "$O/checkpoints" "$S/dot/agent"
echo d >"$O/debug.log"
chmod 0500 "$S/dot/agent"
run "$MIGRATE"
chmod 0700 "$S/dot/agent"
if [[ "$(id -u)" == 0 ]]; then
  echo "  (skipped: root can write a read-only directory)"
else
  assert_equals "3" "$RC" "the run reports what it left"
  assert_contains "left $O/checkpoints" "$OUT" "and names it"
  assert_true "[[ -d '$O/checkpoints' && -f '$S/dot/shell/debug.log' ]]" \
    "the failed entry stays, the next one still moves"
  assert_false "[[ -e '$S/dot/cli/migrations/state-domains.done' ]]" "so the run is retried"
fi

test_start "a_running_gateway_is_left_until_it_stops"
fresh
mkdir -p "$O/ai-serve"
sleep 60 &
SLEEPER=$!
echo "$SLEEPER" >"$O/ai-serve/serve.pid"
run "$MIGRATE"
assert_equals "3" "$RC" "a running gateway exits 3"
assert_contains "dot-ai-proxy stop" "$OUT" "and says how to stop it"
assert_true "[[ -f '$O/ai-serve/serve.pid' ]]" "its state stays"
kill "$SLEEPER" 2>/dev/null
wait "$SLEEPER" 2>/dev/null
SLEEPER=""
run "$MIGRATE"
assert_equals "0" "$RC" "once it stops, the next run moves it"
assert_true "[[ -f '$S/dot/ai/serve/serve.pid' ]]" "to ai/serve"

test_start "dry_run_moves_nothing"
fresh
echo x >"$O/heal.log"
run "$MIGRATE" --dry-run
assert_equals "0" "$RC" "a dry run exits 0"
assert_contains "move $O/heal.log -> $S/dot/doctor/heal.log" "$OUT" "it lists the move"
assert_true "[[ -f '$O/heal.log' && ! -e '$S/dot/doctor' && ! -e '$S/dot/cli/migrations/state-domains.done' ]]" \
  "and changes nothing"

test_start "no_legacy_dir_is_done"
fresh
rmdir "$O"
run "$MIGRATE"
assert_equals "0" "$RC" "nothing to move exits 0"
assert_true "[[ -f '$S/dot/cli/migrations/state-domains.done' ]]" "and marks the run done"

test_start "help_prints_the_usage"
fresh
run "$MIGRATE" --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "bash install/migrate/migrate-state-to-domains.sh [--dry-run] [--verbose]" "$OUT" "and names the options"
assert_not_contains "#" "$OUT" "as text, not as comments"
assert_false "[[ -e '$S/dot' ]]" "and migrates nothing"

test_start "verbose_names_each_move"
fresh
echo x >"$O/heal.log"
run "$MIGRATE" --verbose
assert_equals "0|migrate-state: move $O/heal.log -> $S/dot/doctor/heal.log" "$RC|$OUT" "--verbose lists what it moved"
assert_file_exists "$S/dot/doctor/heal.log" "and moved it"

# A cp that fails stands for a full disk or a file it may not read.
test_start "a_log_that_cannot_be_prepended_is_left"
fresh
mkdir -p "$S/dot/doctor" "$WORK/nocp"
echo old >"$O/heal.log"
echo new >"$S/dot/doctor/heal.log"
printf '#!/bin/sh\nexit 1\n' >"$WORK/nocp/cp"
chmod +x "$WORK/nocp/cp"
PATH="$WORK/nocp:$PATH" run "$MIGRATE"
assert_equals "3" "$RC" "something left behind exits 3"
assert_contains "left $O/heal.log: could not prepend it to $S/dot/doctor/heal.log" "$OUT" "and is named"
assert_equals "old|new" "$(cat "$O/heal.log")|$(cat "$S/dot/doctor/heal.log")" "both logs are as they were"
assert_equals "heal.log" "$(ls "$S/dot/doctor")" "and no temporary file stays"
run "$MIGRATE"
assert_equals "0|old new" "$RC|$(paste -sd' ' - <"$S/dot/doctor/heal.log")" "the next run prepends it"

test_start "bad_usage_exits_1"
fresh
run "$MIGRATE" --bogus
assert_equals "1" "$RC" "an unknown option exits 1"
assert_contains "unknown option --bogus" "$OUT" "and says which"

test_start "rollback_puts_back_what_moved"
fresh
mkdir -p "$O/snapshots/s1" "$S/dot/shell"
echo h >"$O/heal.log"
echo a >"$O/eval-timings.jsonl"
echo b >"$S/dot/shell/eval-timings.jsonl"
run "$MIGRATE"
assert_equals "0" "$RC" "migrated"
run "$ROLLBACK" state-layout --dry-run
assert_equals "0" "$RC" "a dry rollback exits 0"
assert_contains "move $S/dot/doctor/heal.log -> $O/heal.log" "$OUT" "and lists the move back"
assert_true "[[ -f '$S/dot/doctor/heal.log' ]]" "without making it"
run "$ROLLBACK" state-layout
assert_equals "3" "$RC" "a prepended log cannot be split: exits 3"
assert_contains "prepended" "$OUT" "and says so"
assert_equals "h" "$(cat "$O/heal.log")" "a moved file is back"
assert_true "[[ -d '$O/snapshots/s1' && ! -e '$S/dot/config/snapshots' ]]" "a moved dir is back"
assert_false "[[ -e '$S/dot/cli/migrations/state-domains.done' ]]" "the marker is gone, so apply migrates again"
run "$ROLLBACK" state-layout
assert_equals "0" "$RC" "a second rollback has nothing to do"
assert_contains "nothing to undo" "$OUT" "and says so"

test_start "a_clean_rollback_skips_blank_lines"
fresh
echo h >"$O/heal.log"
run "$MIGRATE"
printf '\n' >>"$S/dot/cli/migrations/state-domains.manifest"
run "$ROLLBACK" state-layout
assert_equals "0|rollback-state: downgrade before the next apply, or it moves the state again" "$RC|$OUT" \
  "everything back, a blank line is not an entry, and what to do next"
assert_equals "h" "$(cat "$O/heal.log")" "the file is back"

test_start "rollback_bad_usage_exits_1"
fresh
run "$REPO_ROOT/install/migrate/rollback-state-to-domains.sh" --bogus
assert_equals "1" "$RC" "an unknown option exits 1"
assert_contains "unknown option --bogus" "$OUT" "and says which"

test_start "rollback_names_an_entry_that_is_gone"
fresh
echo h >"$O/heal.log"
echo o >"$O/orphans"
run "$MIGRATE"
rm "$S/dot/doctor/heal.log"
run "$ROLLBACK" state-layout
assert_equals "3" "$RC" "something that stayed exits 3"
assert_contains "stayed $O/heal.log: $S/dot/doctor/heal.log is gone" "$OUT" "and is named"
assert_equals "o" "$(cat "$O/orphans")" "the others are back"

test_start "rollback_puts_back_a_superseded_entry"
fresh
mkdir -p "$S/dot/doctor"
echo old >"$O/orphans"
echo new >"$S/dot/doctor/orphans"
run "$MIGRATE"
run "$ROLLBACK" state-layout
assert_equals "0|old|new" "$RC|$(cat "$O/orphans")|$(cat "$S/dot/doctor/orphans")" \
  "the old copy is back where it was, the new one untouched"

test_start "rollback_leaves_an_entry_whose_old_name_is_taken"
fresh
echo h >"$O/heal.log"
run "$MIGRATE"
echo newer >"$O/heal.log"
run "$ROLLBACK" state-layout
assert_equals "3|newer|h" "$RC|$(cat "$O/heal.log")|$(cat "$S/dot/doctor/heal.log")" \
  "neither file is overwritten"

# render_hook SOURCE: the apply hook rendered by chezmoi with SOURCE as its
# source dir (the script is SOURCE/../install/migrate/...), into $HOOK.
HOOK="$WORK/hook.sh"
render_hook() {
  chezmoi --config "$WORK/chezmoi.json" --source "$1" --destination "$WORK/home" \
    --cache "$WORK/cache" --persistent-state "$WORK/state.boltdb" \
    execute-template <"$REPO_ROOT/defaults/run_before_migrate-state.sh.tmpl" >"$HOOK" 2>/dev/null
}

if command -v chezmoi >/dev/null 2>&1; then
  echo '{}' >"$WORK/chezmoi.json"
  test_start "the_apply_hook_migrates_and_never_fails_the_apply"
  render_hook "$REPO_ROOT/defaults"
  assert_contains "script=\"$REPO_ROOT/install/migrate/migrate-state-to-domains.sh\"" "$(cat "$HOOK")" \
    "the hook runs the script beside its source dir"
  fresh
  echo h >"$O/heal.log"
  run "$HOOK"
  assert_equals "0" "$RC" "a migration exits 0"
  assert_true "[[ -f '$S/dot/doctor/heal.log' ]]" "and the hook ran it"
  fresh
  mkdir -p "$O/ai-serve"
  sleep 60 &
  SLEEPER=$!
  echo "$SLEEPER" >"$O/ai-serve/serve.pid"
  run "$HOOK"
  kill "$SLEEPER" 2>/dev/null
  wait "$SLEEPER" 2>/dev/null
  SLEEPER=""
  assert_equals "0" "$RC" "something left behind still lets the apply go on"
  assert_contains "the next apply tries again" "$OUT" "and says it will retry"
  mkdir -p "$WORK/packaged/defaults"
  render_hook "$WORK/packaged/defaults"
  run "$HOOK"
  assert_equals "0|" "$RC|$OUT" "no script beside the source (a packaged install): a silent no-op"
else
  echo "  (skip) chezmoi not available: the apply hook is not rendered"
fi

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
