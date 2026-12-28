#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot session restore` (plugins/session/libexec/saved.sh): what `dot session
# new` saved and no live terminal has is started again, in its folder, with
# its command word for word; without a terminal to ask on, only with --yes.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
field() { jq -r "$1" <<<"$OUT"; }

sandbox_stub herdr-core <<'EOF'
for word; do printf '[%s]' "$word"; done >>"$WORK/calls"
echo >>"$WORK/calls"
[ "$1" != ls ] || cat "$WORK/live"
[ "$1" != kill ] || grep -q "\"$2\"" "$WORK/live" || exit 1
[ "$1" != run ] || [ ! -e "$WORK/refuse" ]
EOF
SANDBOX_ENV=(DOT_RUNTIME=hc)
SAVED="$SANDBOX_HOME/.local/state/dot/session/saved"
live() { jq -nc '{terminals: [$ARGS.positional[] | {name: .}]}' --args "$@" >"$WORK/live"; }
runs() { grep '^\[run\]' "$WORK/calls"; }
mkdir -p "$WORK/project"

live
sandbox_dot session restore
assert_contains "No sessions to restore" "$OUT" "nothing was saved"
sandbox_dot session new web --cwd "$WORK/project" -- sh -c 'echo "a  b"
exit'
sandbox_dot session new shell --cwd "$WORK/project"
first="$(runs)"

test_start "live_sessions_are_left_alone"
live web shell
sandbox_dot session restore --yes
assert_equals "0" "$RC" "none is lost"
assert_contains "No sessions to restore" "$OUT" "and it says so"

test_start "nothing_starts_unasked"
live shell
: >"$WORK/calls"
sandbox_dot session restore
assert_equals "0" "$RC" "it only lists"
assert_contains "$WORK/project" "$OUT" "the folder is shown"
assert_contains "Nothing started" "$OUT" "with no terminal to ask on"
sandbox_dot session restore --yes --dry-run
assert_equals "" "$(runs)" "nor with --dry-run"

test_start "restore_starts_the_same_command_in_the_same_folder"
live
: >"$WORK/calls"
sandbox_dot session restore --yes
assert_equals "0" "$RC" "both start"
assert_equals "$(sort <<<"$first")" "$(runs | sort)" "word for word what new started"
: >"$WORK/calls"
sandbox_dot session restore shell --yes
assert_equals "1" "$(grep -c '^\[run\]' "$WORK/calls")" "or only the one named"

test_start "one_that_cannot_start"
touch "$WORK/refuse"
sandbox_dot session restore shell --yes
assert_equals "1" "$RC" "the runtime refuses"
rm -f "${WORK:?}/refuse"
rmdir "$WORK/project"
: >"$WORK/calls"
sandbox_dot session restore --yes
assert_equals "1" "$RC" "its folder is gone"
assert_contains "is gone" "$ERR" "and it says so"
assert_equals "" "$(runs)" "it is not started somewhere else"

test_start "stop_forgets"
live shell
sandbox_dot session stop shell
sandbox_dot session stop web
assert_equals "0" "$RC" "one that had ended is only forgotten"
assert_equals "" "$(ls "$SAVED")" "neither is saved"
sandbox_dot session restore web --yes
assert_equals "1" "$RC" "so there is nothing to restore"

test_start "only_you_can_read_a_saved_command"
mkdir "$WORK/project"
sandbox_dot session new web --cwd "$WORK/project"
assert_equals "-rw-------" "$(ls -l "$SAVED/web" | cut -c1-10)" "mode 600"

test_start "refusals"
sandbox_dot session restore 'Not Valid'
assert_equals "64" "$RC" "a name it cannot have"
sandbox_unstub herdr-core
SANDBOX_ENV=()
sandbox_dot session restore
assert_equals "1" "$RC" "neither herdr-core nor tmux"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
