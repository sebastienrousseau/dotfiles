#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot-ai-log hands a run to dot-ai where it can and writes it down itself
# where it cannot, with the old JSON lines moved in once. ollama/bench.py turns
# the answers of Ollama into speeds; a stand-in answers, no model is asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "run_log_and_benchmark"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/run-log.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home/.local/bin" "$WORK/home/.local/share" "$WORK/bin"
TUI="$WORK/home/.local/bin/dot-ai"
# logs ARG...: sets OUT and RC.
logs() {
  RC=0
  OUT="$(env -i HOME="$WORK/home" PATH="$WORK/bin" "$PYTHON" "$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai-log" "$@" 2>&1)" || RC=$?
}
rows() {
  "$PYTHON" -c 'import sqlite3, sys
for row in sqlite3.connect(sys.argv[1]).execute("SELECT delegate, project, agent, exit_code, duration_secs, tokens_in FROM runs ORDER BY id"): print(*row, sep="|")' \
    "$WORK/home/.local/share/dotfiles-ai.db"
}

test_start "a_run_goes_to_the_fast_program_first"
logs claude dot 0 1.5
assert_equals "1" "$RC" "too few words are a mistake"
assert_contains "Usage: dot-ai-log <provider> <project> <exit_code>" "$OUT" "and the words are named"
printf '#!%s\necho "$*"\n' "$BASH" >"$TUI"
chmod +x "${WORK:?}/home/.local/bin/dot-ai"
logs claude dot 0 1.5 40 2026-01-01T00:00:00Z
assert_equals "0|--log-event claude dot 0 1.5 40 2026-01-01T00:00:00Z" "$RC|$OUT" "with all its words"
assert_file_not_exists "$WORK/home/.local/share/dotfiles-ai.db" "and is written by that alone"

test_start "a_program_that_does_not_start_loses_no_run"
printf 'not a program\n' >"$TUI"
cat >"$WORK/home/.local/share/delegate-runs.jsonl" <<'ROWS'
{"delegate": "vibe", "project": "old", "exit_code": "3", "duration_secs": 2, "tokens_in": null}

broken
{"delegate": "vibe", "project": "worse", "exit_code": "many"}
ROWS
logs codex dot 7 1.5 40 2026-01-01T00:00:00Z
assert_equals "0|vibe|old|default|3|2.0|0
codex|dot|default|7|1.5|0" "$RC|$(rows)" "it is written here, after the old ones that can be read"
rm "${TUI:?}"
logs claude dot 0 2 1 2026-01-02T00:00:00Z
assert_equals "3|claude|dot|default|0|2.0|0" "$(rows | wc -l | tr -d ' ')|$(rows | tail -n 1)" "and the old ones move once"

test_start "the_script_that_was_named_dot_ai_is_never_started"
# Up to 0.2.582 it asked Claude whatever words it got, that run was logged too,
# and so on without end: a rollback brings it back.
printf '#!%s\n# Dotfiles AI RAG (Retrieval-Augmented Generation)\n: >"%s/asked"\n' "$BASH" "$WORK" >"$TUI"
chmod +x "${WORK:?}/home/.local/bin/dot-ai"
logs claude dot 0 2 1 2026-01-03T00:00:00Z
assert_equals "0|4" "$RC|$(rows | wc -l | tr -d ' ')" "the run is written here"
printf '#!%s\necho "old name: $*"\n' "$BASH" >"$TUI-tui"
chmod +x "${WORK:?}/home/.local/bin/dot-ai-tui"
logs claude dot 0 2 1 2026-01-03T00:00:00Z
assert_equals "old name: --log-event claude dot 0 2 1 2026-01-03T00:00:00Z" "$OUT" "or by the program under its old name"
assert_file_not_exists "$WORK/asked" "and nobody was asked"

test_start "the_benchmark_turns_answers_into_speeds"
cat >"$WORK/ask.py" <<'PY'
import io, json, runpy, sys, urllib.request
def answer(request, timeout):
    asked = json.loads(request.data)
    print(request.full_url, asked["model"], asked["think"], asked["stream"], file=sys.stderr)
    text = {"eval_count": 50, "eval_duration": 2_000_000_000, "total_duration": 3_500_000_000, "response": "fn reverse"}
    if asked["prompt"].startswith("Go"):
        text |= {"prompt_eval_count": 10, "prompt_eval_duration": 100_000_000}
    return io.BytesIO(json.dumps(text).encode())
urllib.request.urlopen = answer
path, sys.argv = sys.argv[1], sys.argv[1:]
runpy.run_path(path)
PY
bench() { OUT="$("$PYTHON" "$WORK/ask.py" "$REPO_ROOT/defaults/dot_config/ollama/bench.py" "$@" 2>"$WORK/asked")"; }
bench my-model
assert_equals "warmup   25.0 tok/s gen      0.0 tok/s prompt     3.5s total  50 tokens
rust     25.0 tok/s gen      0.0 tok/s prompt     3.5s total  50 tokens
fn reverse
python   25.0 tok/s gen      0.0 tok/s prompt     3.5s total  50 tokens
go       25.0 tok/s gen    100.0 tok/s prompt     3.5s total  50 tokens
java     25.0 tok/s gen      0.0 tok/s prompt     3.5s total  50 tokens" "$OUT" "a line for each, and one answer to read"
assert_equals "http://127.0.0.1:11434/api/generate my-model False False" "$(sort -u "$WORK/asked")" "asked on this computer alone"
bench
assert_contains " qwen3.5-code " "$(head -n 1 "$WORK/asked")" "of our model, unless another is named"

print_summary
