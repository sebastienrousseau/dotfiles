#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for D22 retention enforcement in scripts/tools/log-rotate.sh (P2.5).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

ROTATE="$REPO_ROOT/scripts/tools/log-rotate.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/log-retention.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "prunes_stale_recordings_and_audit_logs_while_keeping_fresh_files"
export HOME="$WORK/home"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_STATE_HOME/dot/recordings" "$XDG_STATE_HOME/dot/ai/cost" "$XDG_STATE_HOME/dot/security"

stale_rec="$XDG_STATE_HOME/dot/recordings/old.cast"
fresh_rec="$XDG_STATE_HOME/dot/recordings/new.cast"
stale_cost="$XDG_STATE_HOME/dot/ai/cost/old.jsonl"
fresh_cost="$XDG_STATE_HOME/dot/ai/cost/new.jsonl"
stale_sec="$XDG_STATE_HOME/dot/security/old.log"
fresh_sec="$XDG_STATE_HOME/dot/security/new.log"

printf 'old\n' >"$stale_rec"
printf 'new\n' >"$fresh_rec"
printf '{}\n' >"$stale_cost"
printf '{}\n' >"$fresh_cost"
printf 'old\n' >"$stale_sec"
printf 'new\n' >"$fresh_sec"

# Set mtime far in the past (2020-01-01) for stale files (>14d and >90d).
touch -t 202001010000 "$stale_rec" "$stale_cost" "$stale_sec"

bash "$ROTATE"
assert_equals 0 $? "log-rotate.sh exits 0"
assert_file_not_exists "$stale_rec" "recording older than 14 days is pruned"
assert_file_exists "$fresh_rec" "fresh recording is preserved"
assert_file_not_exists "$stale_cost" "cost log older than 90 days is pruned"
assert_file_exists "$fresh_cost" "fresh cost log is preserved"
assert_file_not_exists "$stale_sec" "security log older than 90 days is pruned"
assert_file_exists "$fresh_sec" "fresh security log is preserved"

print_summary
