#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The plan of the agent sandbox, asked for without an agent: what it lists of
# the paths that are not there. No sandbox is started.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# sandbox SCRIPT: SCRIPT with the functions of the sandbox, which only shows.
sandbox() { with_lib lib/dot/agent-sandbox.sh 'SBX_SHOWS=1; '"$1"; }

test_start "a_plan_names_the_folders_an_agent_would_get_but_no_missing_file"
sandbox '_sbx_list() { [[ "$1" != STATE ]] || printf "%s\n" "$HOME/folder/" "$HOME/file" "$HOME/there"; }; : >there
  _sbx_state; printf "%s\n" "${SBX_WRITE[@]}"; ls -A'
assert_equals "0|$H/state/dot/cli/agents
$H/folder
$H/there
there" "$RC|$OUT" "and makes neither"

test_start "a_plan_shows_what_is_hidden_only_where_it_exists"
sandbox ': >there; _sbx_rows writes "$HOME/gone" "$HOME/there"; _sbx_rows hidden "$HOME/gone" "$HOME/there"'
assert_equals "0|writes      $H/gone
            $H/there
hidden      $H/there" "$RC|$OUT" "what an agent may write is shown even before it is made"

print_summary
