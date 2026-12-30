#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A command that needs an argument, run without it: it exits 64 (ADR-020
# N10), says so on stderr and shows its own name as it is typed today, on a
# machine that has none of the tools it would use.

set -uo pipefail

REPO_ROOT="${REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"
# shellcheck source=../../framework/cli_sandbox.sh
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

mkdir -p "$SANDBOX_HOME/source"
sandbox_stub chezmoi <<EOF
[ "\$1" != source-path ] || echo "$SANDBOX_HOME/source"
EOF

test_start "a_missing_argument_is_a_usage_error"
while IFS= read -r command; do
  # shellcheck disable=SC2086 # the command is words
  sandbox_dot $command
  assert_equals "64" "$RC" "dot $command: the exit status"
  assert_equals "1" "$(grep -ciE "usage:? +dot $command" <<<"$ERR")" "dot $command: its own usage line, on stderr"
  assert_equals "" "$OUT" "dot $command: nothing on stdout"
done <<'EOF'
agent checkpoint save
agent checkpoint show
agent delegate run
agent mode run
agent mode set
agent mode show
agent run
agent suspend
ai ask
ai pattern edit
ai pattern show
ai run
ai send
cli install
cli new
cli registry set
cli remove
cli show
config add
config import
config init
config profile set
fleet policy set
secret set
secret show
session new
session open
session stop
shell alias show
system schedule set
tool new
ui run
EOF

test_start "a_wrong_option_names_the_command_that_was_typed"
sandbox_stub chezmoi <<EOF
case "\$1" in
  source-path) echo "$SANDBOX_HOME/source" ;;
  apply) echo "  -v, --verbose   Make output more verbose" ;;
esac
EOF
for command in "config apply" "config sync"; do
  # shellcheck disable=SC2086 # the command is words
  sandbox_dot $command --bogus
  assert_equals "64" "$RC" "dot $command --bogus: the exit status"
  assert_contains "usage: dot $command [" "$ERR" "dot $command --bogus: its own name"
done
sandbox_stub dot-ai-proxy <<<"exit 0"
sandbox_dot ai gateway serve bogus
assert_equals "64" "$RC" "dot ai gateway serve bogus: the exit status"
assert_contains "dot ai gateway serve [" "$ERR$OUT" "and its own name"

test_start "an_unknown_name_lists_the_known_ones"
sandbox_dot agent mode set zz
assert_contains "there are: apply, ask, audit, plan" "$ERR$OUT" "agent profiles"
mkdir -p "$SANDBOX_HOME/.config/ai/patterns"
touch "$SANDBOX_HOME/.config/ai/patterns/architect.md"
sandbox_dot ai pattern show zz
assert_contains "architect" "$ERR$OUT" "patterns"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
