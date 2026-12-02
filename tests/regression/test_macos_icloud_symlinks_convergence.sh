#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Regression for: 3e2d2559
# shellcheck disable=SC1090,SC1091
#
# WP-I1: the iCloud links hook converges, reports what it did, keeps its log
# bounded, and writes nothing when opted out (F12: a counted summary, a size
# cap on the log, opt-outs before mkdir). The candidate list's drift check
# is tests/unit/misc/test_macos_icloud_candidates.sh.
#
# 3e2d2559 (#1038) introduced the hook promising a summary it never printed
# and a log that grew without bound.
#
# Every scenario runs against a fresh $HOME under mktemp. bash 3.2 only.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

TEMPLATE="${TEMPLATE:-$REPO_ROOT/defaults/run_before_macos-icloud-symlinks.sh.tmpl}"
WORK="$(mktemp -d -t icloud-conv 2>/dev/null || mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# The hook as chezmoi renders it on macOS: the fixture copy without its OS guard.
cp "$TEMPLATE" "$WORK/hook.tmpl"
RENDERED="$WORK/hook.sh"
sed -e '/^{{- if eq \.chezmoi\.os "darwin" -}}$/d' -e '/^{{- end -}}$/d' "$WORK/hook.tmpl" >"$RENDERED"

# sandbox: a fresh $HOME with iCloud Drive initialised.
sandbox() {
  HOME="$(mktemp -d "$WORK/home.XXXXXX")"
  export HOME
  unset XDG_STATE_HOME DOTFILES_ICLOUD_SYMLINKS DOTFILES_ICLOUD_DRY_RUN
  ICLOUD="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
  mkdir -p "$ICLOUD"
}

test_start "kill_switch_file_writes_nothing"
sandbox
touch "$HOME/.dotfiles.icloud-skip"
out="$(bash "$RENDERED" 2>&1)"
assert_contains "SKIP-ALL" "$out" "the opt-out is reported"
test_start "kill_switch_file_creates_no_state"
assert_equals "no" "$([[ -e "$HOME/.local/state" ]] && echo yes || echo no)" "no state directory is created"

test_start "env_opt_out_writes_nothing"
sandbox
out="$(DOTFILES_ICLOUD_SYMLINKS=0 bash "$RENDERED" 2>&1)"
assert_contains "SKIP-ALL" "$out" "the opt-out is reported"
test_start "env_opt_out_creates_no_state"
assert_equals "no" "$([[ -e "$HOME/.local/state" ]] && echo yes || echo no)" "no state directory is created"

test_start "a_folder_not_in_icloud_yet_is_skipped"
sandbox
mkdir -p "$ICLOUD/Music"
first="$(bash "$RENDERED" 2>&1)"
assert_contains "SKIP 'Downloads': iCloud source does not exist yet" "$first" "Downloads skips while iCloud syncs"
mkdir -p "$ICLOUD/Downloads"
second="$(bash "$RENDERED" 2>&1)"
test_start "a_later_run_links_the_folder"
assert_equals "$ICLOUD/Downloads" "$(readlink "$HOME/Downloads")" "the second run links it"
test_start "a_later_run_keeps_the_first_link"
assert_contains "OK   'Music': already symlinked" "$second" "the first run's link is kept"

test_start "the_run_ends_with_a_counted_summary"
sandbox
mkdir -p "$ICLOUD/Music" "$ICLOUD/Movies" "$HOME/Movies"
touch "$HOME/Movies/clip.mov"
out="$(bash "$RENDERED" 2>&1)"
assert_contains "SUMMARY: 1 linked, 0 already linked, 1 kept (not empty or not ours), 5 waiting for iCloud, 0 synced by macOS, 0 errors" "$out" "one line with every outcome counted"
mkdir -p "$HOME/Documents"
ln -s "$HOME/Documents" "$ICLOUD/Documents"
out="$(bash "$RENDERED" 2>&1)"
test_start "the_summary_counts_native_sync_apart"
assert_contains "SUMMARY: 0 linked, 1 already linked, 1 kept (not empty or not ours), 4 waiting for iCloud, 1 synced by macOS, 0 errors" "$out" "macOS-native sync counted apart"

test_start "dry_run_summary_counts_would_link"
sandbox
mkdir -p "$ICLOUD/Pictures"
out="$(DOTFILES_ICLOUD_DRY_RUN=1 bash "$RENDERED" 2>&1)"
assert_contains "SUMMARY (dry run): 1 would link," "$out" "a dry run says what it would link"
test_start "dry_run_links_nothing"
assert_equals "no" "$([[ -L "$HOME/Pictures" ]] && echo yes || echo no)" "and links nothing"

test_start "the_log_is_capped"
sandbox
log="$HOME/.local/state/dot/system/icloud-symlinks.log"
mkdir -p "$(dirname "$log")"
awk 'BEGIN { for (i = 0; i < 12000; i++) printf "2026-01-01T00:00:00Z [icloud-symlinks] old line %05d padding padding\n", i }' >"$log"
bash "$RENDERED" >/dev/null 2>&1
size="$(wc -c <"$log" | tr -d ' ')"
assert_equals "1" "$([[ "$size" -le 262144 ]] && echo 1 || echo 0)" "the log stays under 256 KiB ($size bytes)"
test_start "the_log_keeps_the_newest_run"
assert_contains "== END run" "$(tail -n 1 "$log")" "the newest run is kept"
test_start "the_log_drops_the_oldest_lines"
assert_equals "0" "$(grep -c 'old line 00000' "$log")" "the oldest lines go first"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
