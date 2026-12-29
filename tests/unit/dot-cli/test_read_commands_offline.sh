#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# No read command may wait for the network to learn what is installed. mise
# resolves "latest" over the network unless MISE_OFFLINE is 1: three seconds
# a question without a connection, and `dot doctor` asked two for every
# missing tool. Here mise notes each question that it was free to go out for.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"
# shellcheck source=../../framework/cli_sandbox.sh
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
# shellcheck source=../../framework/read_commands.sh
source "$SCRIPT_DIR/../../framework/read_commands.sh"

read_commands_stubs
# A tool behind a shim, whose version `dot ai inventory show` asks mise for.
mkdir -p "$SANDBOX_HOME/mise/shims"
printf '#!/bin/sh\necho 1.0.0\n' >"$SANDBOX_HOME/mise/shims/claude"
chmod +x "${SANDBOX_HOME:?}/mise/shims/claude"
sandbox_stub mise <<'EOF'
[ "${MISE_OFFLINE:-0}" = 1 ] || echo "mise $*" >>"$WORK/online"
echo "mise $*" >>"$WORK/asked"
case "$*" in
  "ls --json") echo '{}' ;;
esac
EOF
# shellcheck disable=SC2034 # read_commands.sh reads it
SANDBOX_ENV=(PATH="$STUBS:$SANDBOX_HOME/mise/shims:$WORK/base")
: >"$WORK/online"
read_commands_run offline

test_start "read_commands_ran"
assert_equals "$(read_commands | wc -l | tr -d ' ')" "$(find "$WORK/offline" -name '*.rc' | wc -l | tr -d ' ')" "each read command"
assert_contains "mise which" "$(cat "$WORK/asked")" "the doctor asked mise"

test_start "read_commands_ask_mise_offline"
assert_equals "" "$(sort -u "$WORK/online")" "no question may go to the network"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
