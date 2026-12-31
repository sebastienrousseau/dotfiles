#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# dot doctor's iCloud links row (WP-I1, F11): on macOS it reports what
# `dot system icloud status` counts, warns when a folder could be linked or
# the hook failed, and says what "synced by macOS" means. Elsewhere it is
# absent. Sources the real section with _ok/_warn recorders and a fake
# status script.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/doctor-icloud.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ROWS="$WORK/rows"
_ok() { printf 'ok|%s|%s\n' "$1" "${2:-}" >>"$ROWS"; }
_warn() { printf 'warn|%s|%s\n' "$1" "${2:-}" >>"$ROWS"; }
_fail() { printf 'fail|%s|%s\n' "$1" "${2:-}" >>"$ROWS"; }
source "$REPO_ROOT/plugins/doctor/libexec/diagnose/platform.sh"

# row <os> <status output> [rc]: the row _doctor_icloud_links records.
row() {
  : >"$ROWS"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s"\nexit %s\n' "$2" "${3:-0}" >"$WORK/icloud.sh"
  DOT_DOCTOR_OS="$1" DOT_DOCTOR_ICLOUD="$WORK/icloud.sh" _doctor_icloud_links
  cat "$ROWS"
}

test_start "all_linked_is_ok"
assert_equals "ok|iCloud links|5 linked, 0 unlinked, 0 kept, 0 waiting for iCloud, 0 synced by macOS" \
  "$(row Darwin '5 linked, 0 unlinked, 0 kept, 0 waiting for iCloud, 0 synced by macOS')" "the counts, as status prints them"

test_start "native_sync_is_explained"
assert_contains "synced by macOS (its Desktop & Documents sync owns them)" \
  "$(row Darwin '5 linked, 0 unlinked, 0 kept, 0 waiting for iCloud, 2 synced by macOS')" "what the native count means"

test_start "an_unlinked_folder_warns"
assert_equals "warn|iCloud links|4 linked, 1 unlinked, 0 kept, 2 waiting for iCloud, 0 synced by macOS; link it: dot system icloud apply" \
  "$(row Darwin '4 linked, 1 unlinked, 0 kept, 2 waiting for iCloud, 0 synced by macOS')" "and says how to fix it"

test_start "an_error_warns"
assert_contains "warn|" "$(row Darwin '6 linked, 0 unlinked, 0 kept, 0 waiting for iCloud, 0 synced by macOS, 1 errors')" "a failed folder is a warning"

test_start "opted_out_is_ok"
assert_equals "ok|iCloud links|opted out (found kill-switch file ~/.dotfiles.icloud-skip)" \
  "$(row Darwin 'iCloud links: opted out (found kill-switch file ~/.dotfiles.icloud-skip)')" "the opt-out is reported as such"

test_start "status_failing_warns"
assert_contains "warn|iCloud links|" "$(row Darwin 'boom' 1)" "a failing status is a warning"

test_start "not_set_up_has_no_row"
assert_equals "" "$(row Darwin 'dot system icloud: no chezmoi source' 3)" "no chezmoi source: nothing to report"

test_start "no_row_off_macos"
assert_equals "" "$(row Linux '5 linked, 0 unlinked')" "nothing on Linux"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
