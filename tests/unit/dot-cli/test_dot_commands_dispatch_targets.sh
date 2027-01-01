#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural tests for the thin dispatch command files:
#   plugins/theme/dot-theme             (show, wallpaper set, font install,
#                                        and the switcher's own words)
#   plugins/system/libexec/system.sh  (tune)
#   plugins/security/dot-security       (policy, disk, score, and the
#                                        firewall, telemetry, dns, lock and
#                                        usb hardening)
#   plugins/doctor/libexec/doctor.sh    (backup)
#
# All are pure routers: each subcommand resolves the dotfiles source tree
# and then `exec bash <script>`. What matters is that the right target is
# chosen and the arguments survive, so `bash` is PATH-shadowed with a shim
# that records the hand-off instead of performing it — none of the real
# firewall / tuning / wallpaper scripts ever run.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

# tune left appearance.sh for the system module, backup left security.sh for
# the doctor module (P2.1); the variable names stay.
APPEARANCE="$REPO_ROOT/plugins/system/libexec/system.sh"
THEME="$REPO_ROOT/plugins/theme/dot-theme"
SECURITY="$REPO_ROOT/plugins/doctor/libexec/doctor.sh"
SECURITY_ENTRY="$REPO_ROOT/plugins/security/dot-security"
REAL_BASH="${BASH:-$(command -v bash)}"
REAL_UNAME="$(command -v uname)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox
BIN="$DOTFILES_COV_TMPDIR/bin"
WORK="$DOTFILES_COV_TMPDIR/work"
mkdir -p "$WORK"

test_start "command_files_exist"
assert_file_exists "$APPEARANCE" "plugins/system/libexec/system.sh must exist"
assert_file_exists "$THEME" "plugins/theme/dot-theme must exist"
assert_file_exists "$SECURITY" "plugins/doctor/libexec/doctor.sh must exist"

# The hand-off shim: anything under scripts/ is recorded rather than run,
# everything else (the command file itself, helper subshells) reaches the
# real interpreter.
# The CLI resolves its source dir physically, so the path it hands over can
# be spelled differently from REPO_ROOT (/var is /private/var on macOS);
# strip either spelling.
REPO_PHYSICAL="$(cd "$REPO_ROOT" && pwd -P)"
cat >"$BIN/bash" <<EOF
#!$REAL_BASH
case "\${1:-}" in
  */plugins/theme/libexec/*|*/plugins/system/libexec/tuning/*|*/plugins/doctor/libexec/backup.sh|*/plugins/security/libexec/*)
    rel="\${1#$REPO_ROOT/}"
    rel="\${rel#$REPO_PHYSICAL/}"
    printf 'dispatched %s %s\n' "\$rel" "\${*:2}"
    exit "\${DISPATCH_RC:-0}"
    ;;
esac
exec "$REAL_BASH" "\$@"
EOF
cat >"$BIN/uname" <<EOF
#!$REAL_BASH
if [[ -n "\${FAKE_UNAME:-}" && "\${1:-}" == "-s" ]]; then echo "\$FAKE_UNAME"; exit 0; fi
exec "$REAL_UNAME" "\$@"
EOF
chmod +x "$BIN/bash" "$BIN/uname"

OUT="$WORK/out.txt"
ERR="$WORK/err.txt"
# dispatch <command-file> <args…> — run a command file with the shim on
# PATH. Stdout is captured; stderr is replayed so the coverage runner still
# sees its xtrace records. Echoes the exit status.
dispatch() {
  local file="$1" rc=0
  shift
  PATH="$BIN:/usr/bin:/bin" DOTFILES_SHOW_LOGO=0 \
    "$REAL_BASH" "$file" "$@" </dev/null >"$OUT" 2>"$ERR" || rc=$?
  cat "$ERR" >&2
  printf '%s' "$rc"
}

# ===========================================================================
# plugins/theme/dot-theme
# ===========================================================================
test_start "theme_entry_alone_opens_the_picker"
rc="$(dispatch "$THEME")"
assert_equals "0" "$rc" "no words exits with the switcher's status"
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/switch.sh " "no words runs the switcher with none"

test_start "theme_entry_show_is_the_current_theme"
dispatch "$THEME" show --json >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/switch.sh current --json" "show runs current and keeps its flags"

test_start "theme_entry_passes_other_words_to_the_switcher"
for words in "list" "set dracula" "toggle" "dracula" "wallpaper" "font"; do
  # shellcheck disable=SC2086 # words
  dispatch "$THEME" $words >/dev/null
  assert_file_contains "$OUT" "dispatched plugins/theme/libexec/switch.sh $words" "'$words' reaches the switcher unchanged"
done

test_start "theme_entry_reports_the_switcher_failure"
rc="$(DISPATCH_RC=3 dispatch "$THEME" set nope)"
assert_equals "3" "$rc" "the switcher's exit status comes back"

test_start "theme_wallpaper_set_defaults_to_sync"
dispatch "$THEME" wallpaper set >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/wallpaper-sync.sh" "a bare wallpaper set syncs"
dispatch "$THEME" wallpaper set sync --dry-run >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/wallpaper-sync.sh --dry-run" "explicit sync forwards flags"

test_start "theme_wallpaper_set_rotate_routes_to_the_rotator"
dispatch "$THEME" wallpaper set rotate --once >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/wallpaper-rotate.sh --once" "rotate routes to wallpaper-rotate.sh"

test_start "theme_wallpaper_set_unknown_argument_falls_back_to_sync"
dispatch "$THEME" wallpaper set somefile.heic >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/wallpaper-sync.sh somefile.heic" "an unrecognised argument is passed to sync"

test_start "theme_font_install_defaults_to_install"
dispatch "$THEME" font install >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/fonts/install-nerd-fonts.sh" "a bare font install installs"
dispatch "$THEME" font install install --all >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/fonts/install-nerd-fonts.sh --all" "explicit install forwards flags"

test_start "theme_font_install_patch_routes_to_the_patcher"
dispatch "$THEME" font install patch MyFont.ttf >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/fonts/patch-fonts.sh MyFont.ttf" "patch routes to patch-fonts.sh"

test_start "theme_font_install_unknown_argument_falls_back_to_install"
dispatch "$THEME" font install JetBrains >/dev/null
assert_file_contains "$OUT" "dispatched plugins/theme/libexec/fonts/install-nerd-fonts.sh JetBrains" "an unrecognised argument is passed to the installer"

# ===========================================================================
# plugins/system/libexec/system.sh (tune, from appearance.sh)
# ===========================================================================
test_start "system_module_refuses_other_words"
for word in not-a-subcommand theme wallpaper fonts --help; do
  rc="$(dispatch "$APPEARANCE" "$word")"
  assert_equals "127" "$rc" "'$word' is not a system.sh subcommand (127, N10)"
done
assert_file_contains "$ERR" "is not a command; run 'dot help system'" "the error says so, in the one unknown-command format"

test_start "appearance_tune_selects_the_platform_script"
FAKE_UNAME=Darwin dispatch "$APPEARANCE" tune >/dev/null
assert_file_contains "$OUT" "dispatched plugins/system/libexec/tuning/macos.sh" "macOS tunes with the macOS script"
FAKE_UNAME=Linux dispatch "$APPEARANCE" tune >/dev/null
assert_file_contains "$OUT" "dispatched plugins/system/libexec/tuning/linux.sh" "Linux tunes with the Linux script"

test_start "appearance_tune_refuses_an_unsupported_platform"
rc="$(FAKE_UNAME=SunOS dispatch "$APPEARANCE" tune)"
assert_equals "1" "$rc" "an unsupported platform fails"
assert_file_contains "$OUT" "not supported on this platform" "the refusal explains why"

test_start "appearance_propagates_the_target_exit_status"
rc="$(DISPATCH_RC=3 FAKE_UNAME=Linux dispatch "$APPEARANCE" tune)"
assert_equals "3" "$rc" "the target script's exit status is the command's exit status"

# ===========================================================================
# plugins/doctor/libexec/doctor.sh (backup, from security.sh)
# ===========================================================================
test_start "doctor_module_refuses_other_words"
for word in "" not-a-subcommand firewall policy encrypt-check --help; do
  rc="$(dispatch "$SECURITY" "$word")"
  assert_equals "1" "$rc" "'$word' is not a doctor.sh subcommand"
done
assert_file_contains "$ERR" "Unknown doctor command" "the error names the command"

test_start "security_subcommands_route_to_their_scripts"
# subcommand → target script, with an argument to prove forwarding.
while IFS='|' read -r sub target; do
  [[ -n "$sub" ]] || continue
  dispatch "$SECURITY" "$sub" --dry-run >/dev/null
  assert_file_contains "$OUT" "dispatched plugins/doctor/libexec/$target --dry-run" \
    "$sub routes to $target"
done <<'ROUTES'
backup|backup.sh
ROUTES

test_start "security_entry_spellings_route_to_their_scripts"
while IFS='|' read -r words target; do
  [[ -n "$words" ]] || continue
  # shellcheck disable=SC2086 # words
  dispatch "$SECURITY_ENTRY" $words --dry-run >/dev/null
  assert_file_contains "$OUT" "dispatched plugins/security/libexec/$target --dry-run" "dot security $words runs $target"
done <<'ROUTES'
policy show|policy-show.sh
disk show|encryption-check.sh
status|settings-show.sh all
firewall show|settings-show.sh firewall
score show|security-score.sh
firewall apply|firewall.sh
telemetry apply|telemetry-kill.sh
dns apply|dns-doh.sh
lock apply|lock-screen.sh
usb apply|usb-safety.sh
ROUTES

test_start "security_entry_refuses_an_undeclared_spelling"
for words in "" "score apply" "firewall" "bogus words"; do
  # shellcheck disable=SC2086 # words
  rc="$(dispatch "$SECURITY_ENTRY" $words)"
  assert_equals "127" "$rc" "dot security $words is not built in the entry"
done
assert_file_contains "$ERR" "is not a command" "and says so"

test_start "security_propagates_the_target_exit_status"
rc="$(DISPATCH_RC=2 dispatch "$SECURITY_ENTRY" firewall apply)"
assert_equals "2" "$rc" "the target script's exit status is the command's exit status"

test_start "security_reports_a_missing_target_script"
# run_script falls back to the repo root and then gives up; point the
# resolver at a tree that has neither.
EMPTY_TREE="$WORK/empty-tree/lib/dot"
mkdir -p "$EMPTY_TREE"
for lib in ui.sh ui-ask.sh ui-steps.sh ui-table.sh ui-progress.sh utils.sh sdk.sh platform.sh ai-roster.sh data preflight.sh probe.sh log.sh verified-download.sh; do
  ln -sf "$REPO_ROOT/lib/dot/$lib" "$EMPTY_TREE/$lib"
done
mkdir -p "$WORK/empty-tree/plugins/doctor/libexec"
ln -sf "$SECURITY" "$WORK/empty-tree/plugins/doctor/libexec/doctor.sh"
rc=0
PATH="$BIN:/usr/bin:/bin" DOTFILES_SHOW_LOGO=0 HOME="$WORK/empty-home" \
  CHEZMOI_SOURCE_DIR="$WORK/empty-tree" \
  "$REAL_BASH" "$WORK/empty-tree/plugins/doctor/libexec/doctor.sh" backup \
  >"$OUT" 2>"$ERR" || rc=$?
cat "$ERR" >&2
assert_equals "1" "$rc" "a missing target script is an error"
assert_file_contains "$ERR" "not found" "the error says the script was not found"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
