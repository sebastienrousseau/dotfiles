#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Answers that a planted fault could change without a test noticing: an exit
# status nobody read, a colour at its limit, a program that is not there.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"
PARTS=defaults/.chezmoitemplates

test_start "no_history_of_folders_is_no_failure"
with_lib "$PARTS/aliases/cd/cd-history.aliases.sh" 'RECENT_DIRS=(); dirhistory && echo fine'
assert_equals "0|No directory history found.
fine" "$RC|$OUT" "it says so"

test_start "licences_are_read_only_once_trivy_is_there"
mac='command() { [[ "$2" != trivy ]]; }; uname() { echo Darwin; }; trivy() { echo "trivy $*"; }'
with_functions "$PARTS/aliases/legal/legal.aliases.sh" scan_licenses_fn "$mac; brew() { echo \"brew \$*\"; }; scan_licenses_fn"
assert_equals "0|trivy not found. Installing via homebrew...
brew install trivy
trivy fs . --scanners license" "$RC|$OUT" "Homebrew installs it first"
with_functions "$PARTS/aliases/legal/legal.aliases.sh" scan_licenses_fn "$mac; brew() { return 3; }; scan_licenses_fn || echo \"rc=\$?\""
assert_equals "0|trivy not found. Installing via homebrew...
rc=3" "$RC|$OUT" "and it does not run when that fails"

test_start "a_daemon_that_is_gone_was_not_stopped"
with_functions "$PARTS/functions/misc/caffeine.sh" caffeine_shutdown_daemon 'CAFFEINE_OS=linux CAFFEINE_LOCKFILE=lock CAFFEINE_STATEFILE=state; echo "" >lock
  caffeine_stop_caffeine() { :; }; caffeine_check_daemon() { :; }; caffeine_log_warning() { echo "$1"; }; caffeine_shutdown_daemon || echo "rc=$?"; [[ -e lock ]] || echo "no lock"'
assert_equals "0|Could not stop daemon process, removing lockfile
rc=1
no lock" "$RC|$OUT" "the status says so, and its lock is gone"

test_start "caffeine_is_not_active_without_its_state"
with_functions "$PARTS/functions/misc/caffeine.sh" caffeine_check_active 'CAFFEINE_OS=linux CAFFEINE_STATEFILE=state; caffeine_check_active || echo "rc=$?"'
assert_equals "0|rc=1" "$RC|$OUT" "and says so by its status"

test_start "all_points_are_ok_and_some_are_part"
with_functions plugins/security/libexec/security-score.sh add_points 'TOTAL_POINTS=0 MAX_POINTS=0 JSON_OUTPUT=false VERBOSE=true UI_ENABLED=0 _GL_OK=v _GL_FAIL=x GREEN="" YELLOW="" RED="" NC=""
  _cat_add() { :; }; ui_status() { echo "$*"; }; add_points a 5 5 one; add_points a 2 5 two; add_points a 0 5 three'
assert_equals "0" "$RC" "three lines are written"
assert_contains "[OK]" "$(sed -n 1p <<<"$OUT")" "5 of 5"
assert_contains "[PART]" "$(sed -n 2p <<<"$OUT")" "2 of 5"

test_start "a_score_has_its_colour_from_its_limit_on"
with_functions plugins/security/libexec/security-score.sh print_summary 'MAX_POINTS=100 JSON_OUTPUT=false GREEN=green YELLOW=yellow RED=red NC=.; ui_header() { :; }; grade_of() { echo "$1"; }
  _print_categories() { :; }; _print_recommendations() { :; }; for TOTAL_POINTS in 80 79 60 59; do print_summary 2>/dev/null; done'
assert_equals "green yellow yellow red" "$(grep -oE 'green|yellow|red' <<<"$OUT" | tr '\n' ' ' | sed 's/ $//')" "80, 79, 60 and 59"

test_start "mise_is_updated_by_what_installed_it"
with_functions defaults/dot_local/bin/executable_ai-update "_aiu_mise_method _aiu_mise_core" 'uname() { echo Linux; }; pacman() { [[ "$*" == "-Qs mise" ]]; }; sudo() { echo "sudo $*" >asked; }
  mise() { :; }; step() { echo "$1"; }; ok() { echo ok; }; _aiu_mise_core; cat asked'
assert_equals "0|Checking mise core
ok
sudo pacman -S --noconfirm mise" "$RC|$OUT" "pacman, where pacman has it"

test_start "a_zip_is_opened_by_what_the_machine_has"
no_unzip='command() { [[ "$2" != unzip ]]; }; WINDOWS_TAR=$HOME/tar.exe'
with_functions tools/ci/install-chezmoi-verified.sh extract_zip "$no_unzip"'; printf "#!/bin/sh\necho tar \"\$@\"\n" >tar.exe; chmod +x tar.exe; extract_zip a.zip chezmoi.exe out'
assert_equals "0|tar -xf a.zip -C out chezmoi.exe" "$RC|$OUT" "the tar of Windows without unzip"
with_functions tools/ci/install-chezmoi-verified.sh extract_zip "$no_unzip; extract_zip a.zip chezmoi.exe out"
assert_equals "1|Cannot extract a.zip: neither unzip nor $H/tar.exe is available" "$RC|$OUT" "and without both it says so"

test_start "syft_writes_the_list_of_parts_where_it_is_installed"
with_functions tools/release/package-policy-bundles.sh write_sbom 'bundle_root=bundle sbom_file=parts.json; syft() { echo "syft $*"; }; write_sbom; cat parts.json'
assert_equals "0|syft dir:bundle -o cyclonedx-json" "$RC|$OUT" "of the bundle, as CycloneDX"

print_summary
