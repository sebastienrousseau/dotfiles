#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The steps of vibe_delegate.py on what vibe seldom writes: each kind of tool
# message, a broken session log, prices of your own, a project of TypeScript,
# and an old run log with broken lines.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "vibe_delegate_rare_answers"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/vibe-rare.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home/.vibe" "$WORK/home/.local/share" "$WORK/bin" "$WORK/p"
ln -s "$PYTHON" "$WORK/bin/python3"
# step NAME ARG...: one step in $WORK/p, with stdin; sets OUT and RC.
step() {
  RC=0
  OUT="$(cd "$WORK/p" && env HOME="$WORK/home" PATH="$WORK/bin" PYTHONDONTWRITEBYTECODE=1 ${VARS[@]+"${VARS[@]}"} \
    "$PYTHON" "$REPO_ROOT/defaults/dot_claude/skills/vibe/tools/vibe_delegate.py" "$@" 2>&1)" || RC=$?
}
VARS=()

test_start "each_kind_of_tool_message_has_its_line"
step stream "$WORK/stats" <<'ROWS'
{"role":"tool","tool":"read_file","content":"path: a/b.py\nrest"}
{"role":"tool","tool":"search_replace","content":"Failed: no match"}
{"role":"tool","tool":"search_replace","content":"done"}
{"role":"tool","tool":"grep","content":"a.py:3"}
{"role":"tool","tool":"run_command","content":"ls -l"}
{"role":"tool","tool":"think","content":"\nsecond line"}
{"role":"assistant","content":"  "}
{"role":"user","content":"not shown"}
not json
["a list"]
ROWS
assert_equals "0|  [read]  a/b.py
  [tool]  search_replace [FAIL] Failed: no match
  [tool]  search_replace [OK] done
  [tool]  matches: a.py:3
  [tool]  command: ls -l
  [tool]  
second line
Tool calls: 6  |  warns: 0  |  sr_fails: 1" "$RC|$OUT" "and what is no message has none"
assert_equals '{"tool_calls": 6, "warn_count": 0, "search_replace_fails": 1}' "$(cat "$WORK/stats")" "the counts go on to the log"

test_start "tokens_have_the_price_of_their_model"
cat >"$WORK/home/.vibe/config.toml" <<'ROWS'
[[models]]
name = "other"
[[models]]
name = "devstral-small"
alias = "small"
input_price = 1.0
output_price = 2.0
[[models]]
name = "gift"
input_price = 0.0
output_price = 0.0
ROWS
session() { printf '{"config":{"active_model":"%s"},"stats":{"last_turn_prompt_tokens":%s,"last_turn_completion_tokens":%s,"session_total_llm_tokens":%s}}' "$@" >"$WORK/session"; }
session small 300000 100000 4000000
step tokens "$WORK/session" "$WORK/stats"
assert_contains "(last turn: 300,000+100,000)  |  cost ~\$5.0000" "$OUT" "3 million in at 1 and 1 million out at 2"
assert_contains "would cost ~\$24.0000  (ratio x4.8)" "$OUT" "beside the price of Claude"
session other 1000000 0 0
step tokens "$WORK/session" "$WORK/stats"
assert_contains "cost ~\$1.5000" "$OUT" "a model without a price has the usual one"
session unheard-of 1000000 0 0
step tokens "$WORK/session" "$WORK/stats"
assert_contains "cost ~\$1.5000" "$OUT" "so has one that is not listed"
session gift 0 1000000 0
step tokens "$WORK/session" "$WORK/stats"
assert_contains "Claude Sonnet 4.6 eq: ~\$15.0000" "$OUT" "a free model has no ratio"
session gift 0 0 0
echo broken >"$WORK/stats"
step tokens "$WORK/session" "$WORK/stats"
assert_equals "0|gift" "$RC|$("$PYTHON" -c 'import json,sys; print(json.load(open(sys.argv[1]))["model"])' "$WORK/stats")" "broken counts are begun again"
echo '{' >"$WORK/session"
step tokens "$WORK/session" "$WORK/stats"
assert_contains "0|(token read failed: " "$RC|$OUT" "a broken session log stops nothing"

test_start "changed_files_are_checked_with_what_is_there"
printf 'print(1)\n' >"$WORK/p/good.py"
: >"$WORK/p/page.ts"
: >"$WORK/p/notes.txt"
step syntax "$WORK/count" <<<$'good.py\nnotes.txt\ngone.py\npage.ts'
assert_equals "0|  [SKIP] tsc — no tsconfig.json found, TypeScript not checked
=== SYNTAX OK (1 check(s)) ===|0" "$RC|$OUT|$(cat "$WORK/count")" "one file, and the reason for the other"
printf '#!/bin/sh\necho "tsc $*" >>"%s/asked"\necho "page.ts(1,1): wrong"\nexit 1\n' "$WORK" >"$WORK/bin/tsc"
chmod +x "${WORK:?}/bin/tsc"
cp "$WORK/bin/tsc" "$WORK/bin/go"
step syntax "$WORK/count" <<<page.ts
assert_equals "  [SKIP] tsc — no tsconfig.json found, TypeScript not checked" "$OUT" "no project is checked without its settings"
echo '{}' >"$WORK/p/tsconfig.json"
: >"$WORK/p/main.go"
step syntax "$WORK/count" <<<$'page.ts\nmain.go'
assert_equals "  [SYNTAX ERROR] go vet: page.ts(1,1): wrong
  [SYNTAX ERROR] tsc --noEmit: page.ts(1,1): wrong
=== SYNTAX ERRORS: 2 in 2 check(s) — fix before committing ===|2" "$OUT|$(cat "$WORK/count")" "a project is checked as a whole"

rows() {
  "$PYTHON" -c 'import os, sqlite3, sys
for row in sqlite3.connect(os.path.join(sys.argv[1], ".local/share/dotfiles-ai.db")).execute("SELECT project, agent, wrote_nothing, tokens_in, duration_secs FROM runs ORDER BY id"): print(*row, sep="|")' "$WORK/home"
}
test_start "the_old_run_log_moves_once"
cat >"$WORK/home/.local/share/delegate-runs.jsonl" <<'ROWS'
{"project": "old", "tokens_in": 7}

broken
{"project": "worse", "tokens_in": "many"}
ROWS
echo '{"tool_calls": 3}' >"$WORK/stats"
VARS=(DELEGATE_WORKDIR=/x/new DELEGATE_START_NS=1000000000 DELEGATE_END_NS=3500000000 DELEGATE_EXIT=none)
step log "$WORK/stats"
assert_equals "0|old|default|0|7|0.0
new|default|1|0|2.5" "$RC|$(rows)" "what can be read of it, then this run, which wrote nothing"
VARS=(DELEGATE_WORKDIR=/x/again DELEGATE_AGENT=planner)
step log "$WORK/stats"
assert_equals "again|planner|0|0|0.0" "$(rows | tail -n +3)" "and not a second time; a planner is not to write"
VARS=(DELEGATE_WORKDIR=/x/late DELEGATE_EXIT=124)
step log "$WORK/stats"
assert_equals "late|default|0|0|0.0" "$(rows | tail -n +4)" "nor is one that was stopped"
assert_contains "exit 124" "$OUT" "the end of the run is said"

test_start "a_run_ends_with_the_status_of_its_program"
VARS=()
step run 5 "$BASH" -c 'echo hello; kill -TERM $$'
assert_equals "143|hello" "$RC|$(tr -d '\r' <<<"$OUT")" "a signal is 128 and its number"
step run 5 "$WORK/no-such-program"
assert_equals "127" "$RC" "and one that is not there is 127"
step run 0.2 "$BASH" -c 'read -r -t 2; echo late >late'
assert_equals "124|" "$RC|$(cat "$WORK/p/late" 2>/dev/null)" "and one that takes too long is 124, and is stopped"

test_start "a_step_that_does_not_exist_is_a_mistake"
step wash
assert_equals "2|usage: vibe_delegate.py {run|stream|tokens|syntax|log} ARGS..." "$RC|$OUT" "with the names of those that do"

print_summary
