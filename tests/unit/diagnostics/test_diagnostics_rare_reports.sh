#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The reports of dot doctor and what they leave out: a check that asks no
# program for nothing, and a file that cannot be read is never a pass.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

test_start "health_does_not_ask_gpg_where_it_has_no_folder"
with_functions plugins/doctor/libexec/health.sh _health_has_gpg_key 'gpg() { echo "sec x"; mkdir -p .gnupg; }
  rc=0; _health_has_gpg_key || rc=$?; echo "$rc"; ls -A; mkdir .gnupg; rc=0; _health_has_gpg_key || rc=$?; echo "$rc"
  gpg() { echo "pub x"; }; rc=0; _health_has_gpg_key || rc=$?; echo "$rc"'
assert_equals "0|1
0
1" "$RC|$OUT" "it would make one; with one, only a secret key counts"

test_start "a_drift_report_shows_the_differences_when_there_are_some"
drift='for name in cm untracked orphan stale; do eval "${name}_count=0"; done; total=0 cm_status="" stale_list="" untracked="" orphan_list=""
  ui_header() { :; }; ui_ok() { :; }; ui_warn() { :; }; chezmoi() { echo "asked: $1"; }; report() { SHOW_DIFF="$1" cm_status="$2" _dd_report | grep asked || true; }; '
with_functions plugins/doctor/libexec/drift-dashboard.sh "_dd_section _dd_report" "$drift"'report 0 ""; report 1 ""; report 0 " M f"; echo; report 1 " M f"'
assert_equals "0|
asked: diff" "$RC|$OUT" "and only when they are asked for"

test_start "a_timing_without_a_terminal_draws_no_bar"
timing='require_zsh_starts() { :; }; record_results() { :; }; ui_header() { :; }; BENCHMARK_DIR=b; hyperfine() { echo "$*" | grep -o "style basic" || echo "own style"; }; '
with_functions plugins/doctor/libexec/benchmark.sh run_hyperfine "$timing"'ui_motion_ok() { return 1; }; run_hyperfine; ui_motion_ok() { :; }; run_hyperfine'
assert_equals "0|style basic
own style" "$RC|$(grep style <<<"$OUT")" "hyperfine is told so"

test_start "conflicts_are_those_of_the_release_it_is_in"
with_lib tests/framework/assertions.sh 'unset DOTFILES_DIR; mise="$HOME/installs/github-sebastienrousseau-dotfiles"; mkdir -p "$mise"; ln -s "$ROOT" "$mise/1.0.0"
  "$BASH" "$mise/1.0.0/plugins/doctor/libexec/conflicts.sh" | grep -c "No dotfiles source" || true'
assert_equals "0|0" "$RC|$OUT" "in an install by mise, with no checkout in the home"

test_start "a_snapshot_without_a_time_is_none"
with_functions plugins/doctor/libexec/snapshot.sh _snapshot_json 'date() { return 1; }; rc=0; _snapshot_json || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "it fails, and writes nothing"

test_start "a_verification_without_any_dot_fails"
with_functions plugins/doctor/libexec/verify.sh resolve_dot_bin 'SCRIPT_DIR="$HOME"; command() { return 1; }; dot_source_tree() { return 1; }
  rc=0; resolve_dot_bin || rc=$?; echo "$rc"; mkdir -p co/bin; dot_source_tree() { echo "$HOME/co"; }; rc=0; resolve_dot_bin || rc=$?; echo "$rc"
  : >co/bin/dot; chmod +x co/bin/dot; resolve_dot_bin'
assert_equals "0|1
1
$H/co/bin/dot" "$RC|$OUT" "neither installed nor in a source"

# ── the MCP servers ──────────────────────────────────────────────────────────
levels='log_success() { echo "ok $2"; }; log_fail() { echo "fail $2"; }; '
test_start "rules_that_cannot_be_read_are_a_fault"
with_functions plugins/mcp/libexec/mcp-doctor.sh _mcp_readable_file "$levels"'jq() { :; }; _mcp_json_ok() { [[ "$1" == good ]]; }; _mcp_readable_file rules good; _mcp_readable_file rules bad'
assert_equals "0|ok good
fail not valid JSON, so its rules were not applied: bad" "$RC|$OUT" "not a pass"
with_functions plugins/mcp/libexec/mcp-doctor/sources.sh _mcp_source_ok "$levels"'_mcp_json_ok() { [[ "$1" == good ]]; }; for file in good bad; do rc=0; _mcp_source_ok "$file" || rc=$?; echo "$rc"; done'
assert_equals "0|0
fail not valid JSON, so its servers were not checked: bad
1" "$RC|$OUT" "nor is a list of servers"

print_summary
