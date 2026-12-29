#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# On Windows jq ends each line in CR LF unless it is told --binary. The stand-in
# does the same, on any system: what dot reads from it must be the bare value.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

JQ="$(type -P jq || true)"
if [[ -z "$JQ" ]]; then
  test_skip "jq is not installed"
  print_summary
  exit 0
fi
export JQ
# windows COMMANDS: them in a new home where bash says msys, as Git Bash does.
windows() {
  with_lib tests/framework/assertions.sh 'mkdir -p stubs; export OSTYPE=msys PATH="$HOME/stubs:$PATH"
    printf "#!%s\nset -o pipefail\ncase \" \$* \" in *\" --binary \"*) exec \"%s\" \"\$@\" ;; esac\n\"%s\" \"\$@\" | sed \"s/\\$/\$(printf \"\\\\r\")/\"\n" "$BASH" "$JQ" "$JQ" >stubs/jq
    chmod +x stubs/jq; dot() { "$BASH" "$ROOT/bin/dot" "$@"; }; '"$1"
}
cr=$'\r'

test_start "the_stand_in_ends_a_line_as_windows_does"
windows 'jq -n 1; jq --binary -n 1; echo "[" | jq . 2>/dev/null || echo "status $?"'
assert_equals "0|1$cr
1
status 5" "$RC|$OUT" "or the rest of this proves nothing"

test_start "a_number_from_jq_is_a_number_in_a_check"
windows 'echo "{\"mcpServers\": {\"a\": {\"type\": \"http\", \"url\": \"http://example.invalid\"}}}" >.mcp.json
  dot mcp check --strict 2>&1 || true'
assert_not_contains "arithmetic" "$OUT" "bash can compare it"
assert_not_contains "$cr" "$OUT" "and no line of the report has a carriage return"

test_start "the_name_of_a_module_is_the_bare_name"
windows 'mkdir -p .local/share/dotfiles/modules/one
  echo "{\"name\": \"one\", \"version\": \"1.0.0\", \"description\": \"it\"}" >.local/share/dotfiles/modules/one/installed.json
  dot cli list 2>&1 || true'
assert_contains "v1.0.0 — it" "$OUT" "it is listed"
assert_not_contains "$cr" "$OUT" "without a carriage return"

test_start "the_event_of_an_agent_has_the_bare_session"
windows 'echo "{\"session_id\": \"s1\", \"hook_event_name\": \"Stop\"}" | dot cli hook run --agent codex; cat $(find . -path "*agents*" -type f)'
assert_contains "s1" "$OUT" "it is recorded"
assert_not_contains "$cr" "$OUT" "on the short way through bin/dot as well"

test_start "other_systems_keep_their_own_jq"
with_functions bin/dot _dot_plain_jq 'OSTYPE=linux-gnu; _dot_plain_jq; type -t jq; OSTYPE=msys; command() { return 1; }; _dot_plain_jq; type -t jq'
assert_equals "0|file
file" "$RC|$OUT" "and one that is not installed is not said to be"

print_summary
