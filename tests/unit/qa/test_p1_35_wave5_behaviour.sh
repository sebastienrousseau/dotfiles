#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Behavioural guards for P1.35 wave 5 refactored shell helpers.
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/p1-35-w5.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1. chmod.aliases.sh::show_permissions
test_start "chmod_show_permissions_existing_and_missing"
touch "$WORK/sample.txt"
out="$(bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/aliases/chmod/chmod.aliases.sh"; show_permissions "'"$WORK/sample.txt"'"')"
assert_equals 0 $? "show_permissions succeeds on existing file"
assert_contains "Regular file" "$out" "reports Regular file"
rc=0
bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/aliases/chmod/chmod.aliases.sh"; show_permissions "'"$WORK/missing.txt"'"' >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "show_permissions returns 1 on missing path"

# 2. extract.sh::extract rejects unsupported extension
test_start "extract_rejects_unsupported_extension"
touch "$WORK/archive.unknown"
rc=0
bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/functions/files/extract.sh"; extract "'"$WORK/archive.unknown"'"' >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "unsupported archive extension returns 1"

# 3. caffeine.sh::caffeine dispatch & diagnostic
test_start "caffeine_dispatch_and_diagnostic"
out="$(HOME="$WORK/caf" bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/functions/misc/caffeine.sh"; caffeine version')"
assert_equals 0 $? "caffeine version exits 0"
assert_contains "Caffeine version" "$out" "prints version"

rc=0
HOME="$WORK/caf" bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/functions/misc/caffeine.sh"; caffeine bogus_cmd' >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "caffeine rejects unknown command with exit 1"

diag="$(HOME="$WORK/caf" bash -c '
  source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/functions/misc/caffeine.sh"
  CAFFEINE_OS=linux
  _caffeine_dep_line "sh-present" "sh"
  _caffeine_dep_line "missing-bin" "__no_such_bin_xyz__"
  caffeine_check_active() { return 0; }
  caffeine_check_daemon() { return 1; }
  mkdir -p "$CAFFEINE_CONFIG_DIR"
  echo "4242" >"$CAFFEINE_STATEFILE"
  CAFFEINE_OS=macos
  caffeine_show_diagnostic
')"
assert_contains "sh-present: Found" "$diag" "reports Found for present binary"
assert_contains "missing-bin: Not Found" "$diag" "reports Not Found for absent binary"
assert_contains "Active (PID: 4242)" "$diag" "macOS diagnostic shows active PID"

# 4. security-score.sh::_check_age_key permissions check (600 vs 644)
test_start "security_score_age_key_permissions"
mkdir -p "$WORK/age-home/.config/chezmoi"
touch "$WORK/age-home/.config/chezmoi/key.txt"
chmod 600 "$WORK/age-home/.config/chezmoi/key.txt"
s600="$(HOME="$WORK/age-home" bash "$REPO_ROOT/scripts/diagnostics/security-score.sh" --json 2>/dev/null | sed -n 's/.*"points": \([0-9]*\).*/\1/p')"
chmod 644 "$WORK/age-home/.config/chezmoi/key.txt"
s644="$(HOME="$WORK/age-home" bash "$REPO_ROOT/scripts/diagnostics/security-score.sh" --json 2>/dev/null | sed -n 's/.*"points": \([0-9]*\).*/\1/p')"
assert_equals 0 "$([[ "${s600:-0}" -gt "${s644:-0}" ]] && echo 0 || echo 1)" "600 key awards more points than 644 key ($s600 > $s644)"

# 4b. genpass.sh::_genpass_clipboard returns 0 for both loop and xclip paths
test_start "genpass_clipboard_returns_zero"
mkdir -p "$WORK/gp-cb" "$WORK/gp-xclip"
printf '#!/bin/sh\nexit 0\n' >"$WORK/gp-cb/cb"
printf '#!/bin/sh\nexit 0\n' >"$WORK/gp-xclip/xclip"
chmod +x "$WORK/gp-cb/cb" "$WORK/gp-xclip/xclip"
PATH="$WORK/gp-cb" /bin/bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/functions/security/genpass.sh"; _genpass_clipboard "secret"' >/dev/null
assert_equals 0 $? "_genpass_clipboard returns 0 for cb"
PATH="$WORK/gp-xclip" /bin/bash -c 'source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/functions/security/genpass.sh"; _genpass_clipboard "secret"' >/dev/null
assert_equals 0 $? "_genpass_clipboard returns 0 for xclip"

# 5. install-catppuccin-themes.sh::install_wallpapers via stubbed git
test_start "catppuccin_install_wallpapers_copies_matching_variants"
mkdir -p "$WORK/cat-bin" "$WORK/cat-home"
cat >"$WORK/cat-bin/git" <<'SH'
#!/bin/sh
mkdir -p catppuccin-wallpapers/os catppuccin-wallpapers/misc
printf 'latte-img' >catppuccin-wallpapers/os/cat-latte.png
printf 'other-img' >catppuccin-wallpapers/misc/unrelated.png
SH
printf '#!/bin/sh\nexit 1\n' >"$WORK/cat-bin/sudo"
chmod +x "$WORK/cat-bin/git" "$WORK/cat-bin/sudo"
HOME="$WORK/cat-home" PATH="$WORK/cat-bin:$PATH" bash "$REPO_ROOT/scripts/theme/install-catppuccin-themes.sh" wallpapers >/dev/null 2>&1 || true
assert_file_exists "$WORK/cat-home/.local/share/backgrounds/catppuccin/cat_latte.png" "copies matching latte wallpaper"
assert_file_not_exists "$WORK/cat-home/.local/share/backgrounds/catppuccin/cat_mocha.png" "does not copy unrelated file as mocha"

print_summary
