#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

DOT_CLI="$REPO_ROOT/bin/dot"
STATE_ROOT="$(mktemp -d /tmp/dotfiles-agent-log-test.XXXXXX)"
RUN_STATE_DIR="$STATE_ROOT/run"
REPLAY_STATE_DIR="$STATE_ROOT/replay"
mkdir -p "$RUN_STATE_DIR" "$REPLAY_STATE_DIR"
trap 'rm -rf "$STATE_ROOT"' EXIT

test_start "agent_mode_run_logs_session"
assert_exit_code 0 "XDG_STATE_HOME='$RUN_STATE_DIR' bash '$DOT_CLI' agent mode run ask bash -lc 'exit 0'"

test_start "agent_log_outputs_jsonl"
output=$(XDG_STATE_HOME="$RUN_STATE_DIR" bash "$DOT_CLI" agent log 5 2>/dev/null) || true
if [[ "$output" == *"\"event\":\"session_log\""* ]] || [[ "$output" == *"\"event\":\"session_run_finish\""* ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: agent log emits JSONL events"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: expected agent JSONL output"
  printf '%b\n' "    Output: $output"
fi

test_start "agent_checkpoint_list_outputs_entries"
output=$(XDG_STATE_HOME="$RUN_STATE_DIR" bash "$DOT_CLI" agent checkpoint list 5 2>/dev/null) || true
if [[ "$output" == *"Agent Checkpoints"* ]] || [[ "$output" == *"ready"* ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: checkpoint list shows saved run state"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: expected checkpoint listing output"
  printf '%b\n' "    Output: $output"
fi

test_start "agent_checkpoint_replay_runs"
replay_file="$REPLAY_STATE_DIR/replayed.txt"
assert_exit_code 0 "XDG_STATE_HOME='$REPLAY_STATE_DIR' bash '$DOT_CLI' agent checkpoint save ask bash -lc 'printf replayed > \"$replay_file\"'"
checkpoint_id="$(find "$REPLAY_STATE_DIR/dot/agent/checkpoints" -type f -name '*.json' -exec basename {} .json \;)"
rm -f "$replay_file"
assert_exit_code 0 "XDG_STATE_HOME='$REPLAY_STATE_DIR' bash '$DOT_CLI' agent checkpoint replay \"$checkpoint_id\""
if [[ -f "$replay_file" ]]; then
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: checkpoint replay re-runs the saved command"
else
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: expected replayed command side effect"
fi

test_start "a_secret_in_the_arguments_is_not_kept"
export XDG_STATE_HOME="$RUN_STATE_DIR/masked"
bash "$DOT_CLI" agent mode run --no-sandbox ask env --unset=X echo --password=made-up-1 --api-key made-up-2 \
  TOKEN=made-up-3 "Authorization: Bearer made-up-4" --max-tokens 500 --author me </dev/null >"$RUN_STATE_DIR/said" 2>&1
assert_file_contains "$RUN_STATE_DIR/said" "made-up-2" "the command gets it: $(tail -1 "$RUN_STATE_DIR/said")"
assert_equals "" "$(grep -rl made-up "$XDG_STATE_HOME" || true)" "neither the log nor the checkpoint has it"
kept="$(cat "$XDG_STATE_HOME"/dot/agent/checkpoints/*.json)"
assert_contains "--max-tokens" "$kept" "the rest is there"
assert_contains '"500"' "$kept" "and a number of tokens is no secret"
id="$(basename "$XDG_STATE_HOME"/dot/agent/checkpoints/*.json .json)"
rc=0
out="$(bash "$DOT_CLI" agent checkpoint replay "$id" 2>&1)" || rc=$?
assert_equals "1" "$rc" "it cannot be replayed without"
assert_contains "a secret that was not kept" "$out" "and says why"
unset XDG_STATE_HOME

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
