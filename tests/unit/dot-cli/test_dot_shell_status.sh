#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot shell status` (plugins/shell/libexec/status.sh): the shell, the last
# recorded startup time and the init caches, or that there are none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
field() { jq -r "$1" <<<"$OUT"; }

test_start "nothing_known"
SANDBOX_ENV=(SHELL="$WORK/no-such-shell")
sandbox_dot shell status --json
assert_equals "0" "$RC" "still exit 0"
assert_equals "valid" "$(sandbox_valid shell-status.v1.schema.json)" "valid"
assert_equals "null null 0" "$(field '"\(.version) \(.startup_ms) \(.caches | length)"')" "nothing is made up"
sandbox_dot shell status
assert_contains "not measured yet" "$OUT" "it says how to measure"
assert_contains "the next shell writes them" "$OUT" "and when there will be caches"
assert_not_contains "the oldest" "$OUT" "which have no age yet"

test_start "a_shell_in_use"
sandbox_stub zsh <<'EOF'
echo "zsh 5.9.3 (x86_64)"
EOF
SANDBOX_ENV=(SHELL="$STUBS/zsh")
mkdir -p "$SANDBOX_HOME/.cache/zsh" "$SANDBOX_HOME/.cache/nushell" "$SANDBOX_HOME/.local/state/dot/doctor" "$SANDBOX_HOME/.local/state/dot/shell"
touch "$SANDBOX_HOME/.cache/zsh/fzf-init.zsh" "$SANDBOX_HOME/.cache/zsh/other" "$SANDBOX_HOME/.cache/nushell/a.nu"
touch -t 202001010000 "$SANDBOX_HOME/.cache/zsh/atuin-init.zsh"
metric() { printf '{"schema":"log.v1","time":"%s","level":"info","domain":"doctor","event":"metric","data":{"name":"%s","value":"%s","unit":"ms"}}\n' "$@"; }
{ metric 2026-01-02T00:00:00Z shell_startup_mean 41.5 && metric 2026-01-04T00:00:00Z other 7; } >"$SANDBOX_HOME/.local/state/dot/shell/log.jsonl"
metric 2026-01-01T00:00:00Z shell_startup_mean 90 >"$SANDBOX_HOME/.local/state/dot/doctor/log.jsonl"
sandbox_dot shell status --json
assert_equals "valid" "$(sandbox_valid shell-status.v1.schema.json)" "valid"
assert_equals "5.9.3 41.5 2026-01-02T00:00:00Z" "$(field '"\(.version) \(.startup_ms) \(.startup_measured)"')" "the newest measurement"
assert_equals "zsh:2:true nushell:1:false" "$(field '[.caches[] | "\(.shell):\(.files):\(.oldest_days > 1000)"] | join(" ")')" \
  "init caches only, with the oldest one's age"
sandbox_dot shell status
assert_equals "2" "$(grep -c "the oldest" <<<"$OUT")" "a line for each shell's caches"
assert_not_contains "the next shell writes them" "$OUT" "and none says there are no caches"

test_start "a_shell_that_does_not_answer"
sandbox_stub zsh <<'EOF'
exit 1
EOF
sandbox_dot shell status --json
assert_equals "null" "$(field .version)" "its version is unknown"
sandbox_dot shell status extra
assert_equals "64" "$RC" "an argument it does not take"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
