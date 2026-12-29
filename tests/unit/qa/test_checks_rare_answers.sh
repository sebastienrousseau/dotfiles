#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The checks of the repository on one that lacks something, and the commands
# that touch the machine where the machine refuses: each says what is missing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

test_start "a_command_without_a_page_is_named"
with_functions scripts/qa/docs-coverage.sh record_doc_check 'TOTAL_CHECKS=0 COVERED_CHECKS=0; echo "dot one" >page; record_doc_check one "dot one" page; record_doc_check two "dot two" page; echo "$COVERED_CHECKS/$TOTAL_CHECKS"'
assert_equals "0|Missing documentation: two
1/2" "$RC|$OUT" "and counts as missing"

test_start "a_traced_file_that_is_gone_is_named"
mkdir -p "$WORK/repo/scripts/qa" "$WORK/repo/scripts/dot/commands"
trace_copy "$REPO_ROOT/scripts/qa/traceability-coverage.sh" "$WORK/repo/scripts/qa/traceability-coverage.sh"
trace_doc="$(sed -n 's/^TRACE_DOC=.*REPO_ROOT\/\([^"]*\)".*/\1/p' "$REPO_ROOT/scripts/qa/traceability-coverage.sh")"
mkdir -p "$(dirname "$WORK/repo/$trace_doc")" "$WORK/repo/docs"
: >"$WORK/repo/scripts/qa/untraced.sh"
printf '| BT-001 | first | `scripts/qa/traceability-coverage.sh` | `tests/gone.sh` | `docs` |\n' >"$WORK/repo/$trace_doc"
RC=0
OUT="$("$BASH" "$WORK/repo/scripts/qa/traceability-coverage.sh" 2>&1)" || RC=$?
assert_equals "1" "$RC" "the check fails"
assert_contains "Missing traceability target: BT-001 test ($WORK/repo/tests/gone.sh)" "$OUT" "a test that a row names"
assert_contains "Missing traceability row for implementation: scripts/qa/untraced.sh" "$OUT" "a script that no row names"
assert_contains "Traceability coverage: 3/5 (60.00%)" "$OUT" "and the rest is counted"

test_start "scripts_that_cannot_be_listed_are_no_pass"
with_functions scripts/qa/reliability-audit.sh shell_syntax 'REPO_ROOT="$HOME"; echo "echo ok" >a.sh; shell_syntax && echo passed; find() { command find "$@"; return 1; }; shell_syntax'
assert_equals "1|passed
The scripts could not all be listed, so the syntax check is not complete." "$RC|$OUT" "though those it saw are right"

test_start "the_tests_of_a_change_are_found_by_name"
with_functions scripts/qa/reliability-audit.sh tests_of 'mkdir -p tests/unit; echo "run uninstall.sh" >tests/unit/test_a.sh; echo "run dot-ai" >tests/unit/test_b.sh; echo "a jq one" >tests/unit/test_c.sh; echo "my_uninstall.sh" >tests/unit/test_d.sh
  tests_of scripts/uninstall.sh tests/unit/test_c.sh; echo; tests_of bin/executable_dot-ai.tmpl; echo; tests_of bin/jq scripts/no-test-names-it.sh'
assert_equals "0|tests/unit/test_a.sh
tests/unit/test_c.sh

tests/unit/test_b.sh" "$RC|$OUT" "a test is its own, and neither a short name nor a part of a word counts"

test_start "an_unknown_way_to_check_is_a_mistake"
with_functions plugins/config/libexec/lint.sh cmd_lint 'require_source_dir() { pwd; }; _lint_collect() { files=(a); }; dot_usage_error() { echo "$1"; exit 64; }; cmd_lint chek'
assert_equals "64|unknown lint mode 'chek'" "$RC|$OUT" "and nothing is checked"

test_start "a_kernel_setting_that_cannot_be_kept_is_reported"
with_functions scripts/tuning/linux.sh persist_settings 'PROFILE=server; tuning_linux() { echo "Memory|vm.swappiness|10"; }; ui_err() { echo "$2"; }; sudo() { cat >written; return "$ANSWER"; }
  ANSWER=0; persist_settings; tail -n 2 written; ANSWER=1; persist_settings; echo "went on"'
assert_equals "1|# Memory
vm.swappiness = 10
not kept for the next start: /etc/sysctl.d/99-dotfiles.conf could not be written" "$RC|$OUT" "and nothing after it runs"

test_start "a_page_opens_with_what_the_system_has"
trace_functions "$REPO_ROOT/scripts/dot/commands/manual.sh" "$WORK/part" open_file
trace_moved "$WORK/part" "$WORK/open" /usr/bin/open "$WORK/mac-open"
trace_as "$WORK/open" "$REPO_ROOT/scripts/dot/commands/manual.sh"
printf '#!/bin/sh\necho "open $1"\n' >"$WORK/mac-open" && chmod +x "${WORK:?}/mac-open"
OUT="$("$BASH" -c 'unset DOT_OPENER; . "$1"; ui_info() { echo "$2"; }; command() { [[ "$2" != xdg-open ]]; }; gio() { echo "gio $*"; }; uname() { echo "$system"; }
  for system in Darwin Linux Haiku; do open_file "a b"; done' _ "$WORK/open" 2>&1)"
assert_equals "open a b
gio open a b
saved to: a b" "$OUT" "on macOS, on GNOME and elsewhere"

test_start "the_nix_store_is_packed_only_when_asked"
trace_functions "$REPO_ROOT/scripts/ops/bundle.sh" "$WORK/part" _bundle_nix
trace_moved "$WORK/part" "$WORK/bundle" /nix/ "$WORK/nix/"
trace_as "$WORK/bundle" "$REPO_ROOT/scripts/ops/bundle.sh"
mkdir -p "$WORK/nix/store"
OUT="$(HOME=/h "$BASH" -c 'set -eu; . "$1"; ui_warn() { echo "$1"; }; paths_to_bundle=(a); _bundle_nix; echo "${paths_to_bundle[*]}"; DOTFILES_BUNDLE_NIX=1; _bundle_nix; echo "${paths_to_bundle[*]}"' _ "$WORK/bundle" 2>&1)"
assert_equals "a
Including Nix store. This will be very large.
a $WORK/nix/store $WORK/nix/var/nix /h/.nix-profile" "$OUT" "and said to be large"

test_start "a_setup_without_chezmoi_applies_nothing"
with_functions scripts/ops/setup.sh apply_dotfiles 'command() { return 1; }; chezmoi() { echo applied; }; ui_warn() { echo "$1: $2"; }; apply_dotfiles'
assert_equals "0|chezmoi: Not installed" "$RC|$OUT" "and says so"

print_summary
