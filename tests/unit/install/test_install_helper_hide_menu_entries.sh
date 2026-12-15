#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

HELPER_FILE="$REPO_ROOT/install/lib/hide_menu_entries.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/hide-menu.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "helper_exists_and_parses"
assert_file_exists "$HELPER_FILE" "helper should exist"
bash -n "$HELPER_FILE"
assert_equals 0 $? "helper parses cleanly"

test_start "hides_system_and_flatpak_duplicates_skips_missing_and_restores_native"
mkdir -p "$WORK/bin" "$WORK/home/.local/share/applications" "$WORK/sys" "$WORK/flatpak"
cat >"$WORK/bin/uname" <<'SH'
#!/usr/bin/env bash
echo "Linux"
SH
cat >"$WORK/bin/update-desktop-database" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$1" >"${UPDATE_DB_LOG:?}"
SH
chmod +x "$WORK/bin/uname" "$WORK/bin/update-desktop-database"

printf '[Desktop Entry]\nName=Vim\nNoDisplay=false\n' >"$WORK/sys/vim.desktop"
printf '[Desktop Entry]\nName=Brave\n' >"$WORK/flatpak/com.brave.Browser.desktop"
printf '[Desktop Entry]\nName=Chrome\nNoDisplay=true\n' >"$WORK/home/.local/share/applications/google-chrome.desktop"

out="$(
  HOME="$WORK/home" \
    PATH="$WORK/bin:$PATH" \
    DOTFILES_SYS_APPS_DIR="$WORK/sys" \
    DOTFILES_FLATPAK_APPS_DIR="$WORK/flatpak" \
    UPDATE_DB_LOG="$WORK/db.log" \
    bash "$HELPER_FILE" 2>&1
)"
rc=$?
assert_equals 0 "$rc" "hide_menu_entries completes cleanly when some apps are absent"
assert_contains "Menu cleanup complete." "$out" "reaches completion after loop"
assert_file_contains "$WORK/home/.local/share/applications/vim.desktop" "NoDisplay=true" "flips existing NoDisplay=false to true"
assert_file_contains "$WORK/home/.local/share/applications/com.brave.Browser.desktop" "NoDisplay=true" "inserts NoDisplay=true for flatpak entry"
assert_file_not_exists "$WORK/home/.local/share/applications/google-chrome.desktop" "removes hidden native override"
assert_file_contains "$WORK/db.log" "$WORK/home/.local/share/applications" "refreshes desktop database"

print_summary
