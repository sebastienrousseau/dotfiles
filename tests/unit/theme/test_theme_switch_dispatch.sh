#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural tests for plugins/theme/libexec/switch.sh: every subcommand, the
# light/dark toggle, family cycling, system-appearance sync on both
# platforms, the interactive picker, and the guards for a missing source
# tree or data file.
#
# The script runs from its real location against a synthetic chezmoi source
# tree (CHEZMOI_SOURCE_DIR), so nothing reads or writes the real dotfiles.
# dot-theme-sync is a recording stub, so no theme is ever applied; the
# rebuild hand-off is intercepted through a PATH-shadowed bash.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

SCRIPT_FILE="$REPO_ROOT/plugins/theme/libexec/switch.sh"
REAL_BASH="${BASH:-$(command -v bash)}"
REAL_UNAME="$(command -v uname)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox
# Colour and picker scenarios control NO_COLOR explicitly.
unset NO_COLOR
BIN="$DOTFILES_COV_TMPDIR/bin"
WORK="$DOTFILES_COV_TMPDIR/work"
mkdir -p "$WORK"

test_start "script_exists"
assert_file_exists "$SCRIPT_FILE" "plugins/theme/libexec/switch.sh must exist"

_pass() {
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST"
}
_fail() {
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $1"
}

# ---------------------------------------------------------------------------
# Synthetic chezmoi source tree, with the .chezmoiroot indirection the real
# repo uses. Three families: two paired (dark+light), one dark-only, plus the
# synthetic `fallback` family the switcher must always hide.
# ---------------------------------------------------------------------------
SRC="$WORK/src"
mkdir -p "$SRC/defaults/.chezmoidata" "$SRC/defaults/.theme-manifest"
echo "defaults" >"$SRC/.chezmoiroot"
DATA_FILE="$SRC/defaults/.chezmoidata.toml"
THEMES_FILE="$SRC/defaults/.theme-manifest/themes.toml"
cat >"$DATA_FILE" <<'TOML'
theme = "bloom-dark"
theme_family = "bloom"
theme_mode = "auto"
TOML
cat >"$THEMES_FILE" <<'TOML'
[themes.bloom-dark]
family = "bloom"
mode = "dark"

[themes.bloom-light]
family = "bloom"
mode = "light"

[themes.maui-dark]
family = "maui"
mode = "dark"

[themes.maui-light]
family = "maui"
mode = "light"

[themes.solo-dark]
family = "solo"
mode = "dark"

[themes.fallback-dark]
family = "fallback"
mode = "dark"

[themes.fallback-light]
family = "fallback"
mode = "light"
TOML

WALLPAPERS="$WORK/wallpapers"
mkdir -p "$WALLPAPERS"
# maui is the user's own, bloom comes with the release.
mkdir -p "$WORK/data/dotfiles"
printf '[themes.maui-%s]\nfamily = "maui"\nsource = "custom"\n' dark light >"$WORK/data/dotfiles/themes.toml"
export XDG_DATA_HOME="$WORK/data" XDG_CACHE_HOME="$WORK/cache"

# ---------------------------------------------------------------------------
# Stubs
# ---------------------------------------------------------------------------
SYNC_CALLS="$WORK/theme-sync.calls"
cat >"$BIN/dot-theme-sync" <<EOF
#!$REAL_BASH
printf '%s\n' "\$*" >>"$SYNC_CALLS"
echo "theme-sync applied \$*"
exit 0
EOF
cat >"$BIN/uname" <<EOF
#!$REAL_BASH
if [[ -n "\${FAKE_UNAME:-}" && "\${1:-}" == "-s" ]]; then echo "\$FAKE_UNAME"; exit 0; fi
exec "$REAL_UNAME" "\$@"
EOF
cat >"$BIN/defaults" <<EOF
#!$REAL_BASH
[[ "\${1:-}" == read ]] || exit 0
[[ "\${FAKE_APPLE_DARK:-0}" == "1" ]] || exit 1
echo Dark
EOF
cat >"$BIN/gsettings" <<EOF
#!$REAL_BASH
[[ "\${1:-}" == get ]] && printf "'%s'\n" "\${FAKE_COLOR_SCHEME:-prefer-dark}"
exit 0
EOF
# The picker: dot-ui pick echoes the row the test asked for.
cat >"$BIN/dot-ui" <<EOF
#!$REAL_BASH
if [[ "\${1:-}" == pick ]]; then
  input="\$(cat)"
  [[ -n "\${FAKE_PICK:-}" ]] && printf '%s\n' "\$FAKE_PICK"
  exit "\${FAKE_PICK_RC:-0}"
fi
exit 0
EOF
# switch.sh hands `rebuild` off with `bash <script-dir>/rebuild-themes.sh`;
# `bash` resolves through PATH, so a shim can answer for it and exec the real
# interpreter for everything else. The real rebuild-themes.sh scans the
# host's wallpapers and rewrites theme data — it must never run here.
cat >"$BIN/bash" <<EOF
#!$REAL_BASH
case "\${1:-}" in
  *rebuild-themes.sh)
    printf 'rebuild-invoked %s\n' "\${*:2}"
    exit 0
    ;;
esac
exec "$REAL_BASH" "\$@"
EOF
chmod +x "$BIN/dot-theme-sync" "$BIN/uname" "$BIN/defaults" "$BIN/gsettings" \
  "$BIN/dot-ui" "$BIN/bash"

OUT="$WORK/out.txt"
ERR="$WORK/err.txt"
# switch <args…> — run the theme switcher against the synthetic source tree.
# Stdout is captured; stderr is replayed onto fd 2 so the coverage runner
# still receives the xtrace records. Echoes the exit status.
switch() {
  local rc=0
  CHEZMOI_SOURCE_DIR="$SRC" \
    DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
    FAKE_APPLE_DARK="${FAKE_APPLE_DARK:-1}" \
    PATH="$BIN:/usr/bin:/bin" \
    "$REAL_BASH" "$SCRIPT_FILE" "$@" </dev/null >"$OUT" 2>"$ERR" || rc=$?
  cat "$ERR" >&2
  printf '%s' "$rc"
}
set_theme_to() {
  local theme="$1" mode="${2:-auto}" family
  family="${theme%-dark}"
  [[ "$family" != "$theme" ]] || family="${theme%-light}"
  printf 'theme = "%s"\ntheme_family = "%s"\ntheme_mode = "%s"\n' \
    "$theme" "$family" "$mode" >"$DATA_FILE"
}
last_sync() { tail -n 1 "$SYNC_CALLS" 2>/dev/null; }

# ===========================================================================
# Listing and current state
# ===========================================================================
test_start "list_shows_only_paired_families"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
rc="$(switch list)"
assert_equals "0" "$rc" "list exits 0"
assert_file_contains "$OUT" "bloom" "the paired bloom family is listed"
assert_file_contains "$OUT" "maui" "the paired maui family is listed"
assert_output_not_contains "solo" "cat '$OUT'"
assert_output_not_contains "fallback" "cat '$OUT'"

test_start "list_labels_wallpaper_provenance"
assert_file_contains "$OUT" "Custom" "a family made from your image is Custom"
assert_file_contains "$OUT" "Shipped" "a family of the release is Shipped"

test_start "list_marks_the_active_family"
assert_file_contains "$OUT" "(current)" "the active family is flagged"

test_start "current_reports_theme_family_and_mode"
rc="$(switch current)"
assert_equals "0" "$rc" "current exits 0"
assert_file_contains "$OUT" "bloom-dark (bloom, dark; auto)" "current names the resolved theme, family and auto preference"

test_start "current_reports_light_mode"
set_theme_to bloom-light
switch current >/dev/null
assert_file_contains "$OUT" "bloom-light (bloom, light; auto)" "a light theme is reported as light"

test_start "current_prefers_the_machine_local_chezmoi_override"
mkdir -p "$XDG_CONFIG_HOME/chezmoi"
printf '[data]\ntheme = "maui-dark"\n' >"$XDG_CONFIG_HOME/chezmoi/chezmoi.toml"
switch current >/dev/null
assert_file_contains "$OUT" "maui-dark" "the chezmoi.toml override wins over .chezmoidata.toml"
rm -f "$XDG_CONFIG_HOME/chezmoi/chezmoi.toml"

# ===========================================================================
# Explicit selection
# ===========================================================================
test_start "set_delegates_to_dot_theme_sync"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
rc="$(switch set maui-light)"
assert_equals "0" "$rc" "set exits 0"
assert_equals "maui-light" "$(last_sync)" "the requested theme is handed to dot-theme-sync"

test_start "set_family_enables_auto_mode"
: >"$SYNC_CALLS"
rc="$(switch set maui)"
assert_equals "0" "$rc" "setting a paired family exits 0"
assert_equals "maui-dark --auto" "$(last_sync)" "a family resolves to system appearance in auto mode"

test_start "a_bare_theme_name_is_treated_as_a_quick_switch"
: >"$SYNC_CALLS"
rc="$(switch maui-dark)"
assert_equals "0" "$rc" "a known theme name exits 0"
assert_equals "maui-dark" "$(last_sync)" "the theme name is handed to dot-theme-sync"

test_start "an_unknown_argument_is_rejected"
: >"$SYNC_CALLS"
rc="$(switch definitely-not-a-theme)"
assert_equals "127" "$rc" "an unknown argument names no command (ADR-020 N10)"
assert_file_contains "$ERR" "dot: 'dot theme definitely-not-a-theme' is not a command; run 'dot help theme'" "the error is the CLI's one message for that"
assert_empty "$(last_sync)" "nothing is applied for an unknown argument"

# ===========================================================================
# Toggle and family cycling
# ===========================================================================
test_start "toggle_switches_dark_to_light"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
switch toggle >/dev/null
assert_equals "bloom-light" "$(last_sync)" "a dark theme toggles to its light pair"

test_start "toggle_switches_light_to_dark"
set_theme_to bloom-light
: >"$SYNC_CALLS"
switch toggle >/dev/null
assert_equals "bloom-dark" "$(last_sync)" "a light theme toggles to its dark pair"

test_start "toggle_from_an_unsuffixed_theme_uses_the_default_pair"
set_theme_to plain
: >"$SYNC_CALLS"
switch toggle >/dev/null
assert_equals "maui-dark" "$(last_sync)" "an unsuffixed theme falls back to the default dark theme"

test_start "family_cycles_to_the_next_paired_family"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
switch family >/dev/null
assert_equals "maui-dark --auto" "$(last_sync)" "bloom cycles to Maui while retaining auto mode"

test_start "family_wraps_around_and_preserves_light_mode"
set_theme_to maui-light
: >"$SYNC_CALLS"
switch family >/dev/null
assert_equals "bloom-light --auto" "$(last_sync)" "the last family wraps while retaining auto mode"

test_start "family_from_an_unknown_family_starts_at_the_first"
set_theme_to solo-dark
: >"$SYNC_CALLS"
switch family >/dev/null
assert_equals "bloom-dark --auto" "$(last_sync)" "an unknown family starts the auto-mode cycle over"

# ===========================================================================
# System-appearance sync
# ===========================================================================
test_start "sync_follows_a_light_macos_appearance"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
FAKE_UNAME=Darwin FAKE_APPLE_DARK=0 switch sync >/dev/null
assert_file_contains "$OUT" "System is light" "the light system appearance is announced"
assert_equals "bloom-light --auto" "$(last_sync)" "dotfiles follow macOS into light mode and retain auto"

test_start "sync_follows_a_dark_macos_appearance"
set_theme_to bloom-light
: >"$SYNC_CALLS"
FAKE_UNAME=Darwin FAKE_APPLE_DARK=1 switch sync >/dev/null
assert_file_contains "$OUT" "System is dark" "the dark system appearance is announced"
assert_equals "bloom-dark --auto" "$(last_sync)" "dotfiles follow macOS into dark mode and retain auto"

test_start "sync_follows_a_light_gnome_colour_scheme"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
FAKE_UNAME=Linux FAKE_COLOR_SCHEME=prefer-light switch sync >/dev/null
assert_equals "bloom-light --auto" "$(last_sync)" "GNOME's prefer-light is honoured"

test_start "sync_is_a_no_op_when_already_matching"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
FAKE_UNAME=Linux FAKE_COLOR_SCHEME=prefer-dark switch sync >/dev/null
assert_file_contains "$OUT" "already match" "a matching system needs no change"
assert_empty "$(last_sync)" "nothing is applied when the modes already agree"

test_start "manual_mode_disables_auto_even_when_variant_matches"
set_theme_to bloom-dark auto
: >"$SYNC_CALLS"
switch mode dark >/dev/null
assert_equals "bloom-dark" "$(last_sync)" "explicit dark mode is persisted as manual"

test_start "background_sync_respects_manual_mode"
set_theme_to bloom-light light
: >"$SYNC_CALLS"
FAKE_UNAME=Darwin FAKE_APPLE_DARK=1 switch sync --if-auto >/dev/null
assert_file_contains "$OUT" "manual mode active" "background sync explains why it skipped"
assert_empty "$(last_sync)" "background watcher does not override manual mode"

test_start "mode_auto_reenables_system_following"
set_theme_to bloom-light light
: >"$SYNC_CALLS"
FAKE_UNAME=Darwin FAKE_APPLE_DARK=1 switch mode auto >/dev/null
assert_equals "bloom-dark --auto" "$(last_sync)" "auto mode resolves and records the system variant"

# ===========================================================================
# Interactive picker
# ===========================================================================
test_start "the_picker_applies_the_selected_family"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
rc="$(FAKE_PICK="○  maui                                 Custom" switch)"
assert_equals "0" "$rc" "the picker exits 0"
assert_equals "maui-dark --auto" "$(last_sync)" "the picked family follows the system appearance"

test_start "picking_the_active_family_changes_nothing"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
FAKE_PICK="✓  bloom                                Shipped  dark" switch >/dev/null
assert_file_contains "$OUT" "already on bloom-dark" "re-picking the active family is reported, not re-applied"
assert_empty "$(last_sync)" "no theme is applied"

test_start "cancelling_the_picker_applies_nothing"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
rc="$(FAKE_PICK="" FAKE_PICK_RC=1 switch)"
assert_equals "0" "$rc" "a cancelled pick still exits 0"
assert_empty "$(last_sync)" "cancelling applies nothing"
assert_file_contains "$OUT" "no selection" "a cancelled pick says the theme is unchanged"

test_start "set_with_no_name_refuses_in_a_non_interactive_session"
# ui_pick reports "no selector could run" exactly as it reports a cancel, so
# without this guard a forgotten argument would exit 0 having done nothing —
# the same "did nothing looks like success" failure the picker fix is about.
: >"$SYNC_CALLS"
rc=0
CHEZMOI_SOURCE_DIR="$SRC" DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
  DOTFILES_NONINTERACTIVE=1 PATH="$BIN:/usr/bin:/bin" \
  "$REAL_BASH" "$SCRIPT_FILE" set </dev/null >"$OUT" 2>"$ERR" || rc=$?
cat "$ERR" >&2
assert_equals "1" "$rc" "a non-interactive 'set' with no name fails"
assert_file_contains "$OUT" "dot theme set <name>" "the usage is printed"
assert_empty "$(last_sync)" "nothing is applied"

test_start "set_with_an_empty_name_opens_the_picker"
set_theme_to bloom-dark
: >"$SYNC_CALLS"
rc="$(FAKE_PICK="○  maui                                 Custom" switch set "")"
assert_equals "0" "$rc" "set with an empty name exits 0"
assert_equals "maui-dark --auto" "$(last_sync)" "an empty name falls through to the auto-mode picker"

test_start "set_with_no_name_at_all_opens_the_picker"
# Regression: the dispatcher's `set` arm called `set_theme "$1"` after the
# shift, so with no theme name the script died on the unset positional under
# `set -u` — before set_theme's own empty-string check could open the picker
# that `dot help theme` documents ("Set theme (interactive if no name)").
set_theme_to bloom-dark
: >"$SYNC_CALLS"
rc="$(FAKE_PICK="○  maui                                 Custom" switch set)"
assert_equals "0" "$rc" "set with no name exits 0"
assert_equals "maui-dark --auto" "$(last_sync)" "no name falls through to the auto-mode picker"
assert_output_not_contains "unbound variable" "cat '$ERR'"

test_start "set_with_no_name_keeps_its_status_honest_on_the_system_bash"
# The same abort was also a reporting bug, and a macOS-only one. On bash 3.2
# — still /bin/bash on macOS — a script that aborts under `set -u` while an
# EXIT trap is installed exits 0, not 1: the status is already gone by the
# time the handler runs, so no handler can restore it. switch.sh installs
# `trap cleanup EXIT`, so `dot theme set` announced "$1: unbound variable"
# and then reported success to its caller. Measured on this repo:
#
#     /bin/bash (3.2)   rc=0 + "unbound variable" on stderr
#     bash 5.x          rc=1 + "unbound variable" on stderr
#
# There is no unguarded expansion left in switch.sh, so the abort — and with
# it the only status-losing path on 3.2 — cannot happen. What this pins on
# both shells: rc=0 must mean the command actually did its work.
if [[ -x /bin/bash ]]; then
  set_theme_to bloom-dark
  : >"$SYNC_CALLS"
  rc=0
  CHEZMOI_SOURCE_DIR="$SRC" \
    DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
    FAKE_APPLE_DARK=1 \
    FAKE_PICK="○  maui                                 Custom" \
    PATH="$BIN:/usr/bin:/bin" \
    /bin/bash "$SCRIPT_FILE" set </dev/null >"$OUT" 2>"$ERR" || rc=$?
  cat "$ERR" >&2
  assert_equals "0" "$rc" "set with no name exits 0 under the system bash"
  assert_equals "maui-dark --auto" "$(last_sync)" "the exit status matches what was applied"
  assert_output_not_contains "unbound variable" "cat '$ERR'"

  # The EXIT trap must not mask an ordinary failure either.
  rc=0
  CHEZMOI_SOURCE_DIR="$SRC" DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
    PATH="$BIN:/usr/bin:/bin" \
    /bin/bash "$SCRIPT_FILE" definitely-not-a-theme </dev/null >"$OUT" 2>"$ERR" || rc=$?
  cat "$ERR" >&2
  assert_equals "127" "$rc" "an unknown argument still fails under the system bash"
else
  _fail "/bin/bash not found"
fi

test_start "a_listed_theme_takes_its_family_from_themes_toml"
# The family comes from the theme's own [themes.<name>] table, even when it
# differs from the name: aurora-dark belongs to maui. Suffix-stripping
# would say "aurora", and reading another table would say "bloom".
cp "$THEMES_FILE" "$WORK/themes.toml.orig"
printf '\n[themes.aurora-dark]\nfamily = "maui"\nmode = "dark"\n' >>"$THEMES_FILE"
set_theme_to aurora-dark
rc="$(switch current)"
assert_equals "0" "$rc" "a listed theme reports"
assert_file_contains "$OUT" "aurora-dark (maui, dark" "the family is read from its own table"
# The mode, too: aurora-dusk is light, though every table before it in the
# file says dark and its name has no -light suffix to fall back on.
printf '\n[themes.aurora-dusk]\nfamily = "maui"\nmode = "light"\n' >>"$THEMES_FILE"
set_theme_to aurora-dusk
rc="$(switch current)"
assert_file_contains "$OUT" "aurora-dusk (maui, light" "the mode is read from its own table"
cp "$WORK/themes.toml.orig" "$THEMES_FILE"

test_start "a_theme_absent_from_themes_toml_falls_back_to_suffix_stripping"
# theme_family cannot read a family for an unlisted theme, so it strips
# the -dark/-light suffix instead.
set_theme_to ghost-light
rc="$(switch current)"
assert_equals "0" "$rc" "an unlisted theme still reports"
assert_file_contains "$OUT" "ghost-light (ghost, light; auto)" "the family is derived from the name"

test_start "family_falls_back_to_the_default_when_nothing_is_paired"
UNPAIRED_SRC="$WORK/unpaired-src"
mkdir -p "$UNPAIRED_SRC/.chezmoidata" "$UNPAIRED_SRC/.theme-manifest"
printf 'theme = "solo-dark"\n' >"$UNPAIRED_SRC/.chezmoidata.toml"
printf '[themes.solo-dark]\nfamily = "solo"\nmode = "dark"\n' \
  >"$UNPAIRED_SRC/.theme-manifest/themes.toml"
: >"$SYNC_CALLS"
rc=0
CHEZMOI_SOURCE_DIR="$UNPAIRED_SRC" DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
  PATH="$BIN:/usr/bin:/bin" \
  "$REAL_BASH" "$SCRIPT_FILE" family >"$OUT" 2>"$ERR" || rc=$?
cat "$ERR" >&2
assert_equals "0" "$rc" "family exits 0 with no paired families"
assert_equals "maui-dark" "$(last_sync)" "with nothing to cycle, the Maui default dark theme is applied"

# ===========================================================================
# Help and rebuild
# ===========================================================================
test_start "help_lists_the_commands_and_current_theme"
set_theme_to bloom-dark
for flag in help --help -h; do
  rc="$(switch "$flag")"
  assert_equals "0" "$rc" "$flag exits 0"
done
assert_file_contains "$OUT" "Interactive theme picker" "the picker is documented"
assert_file_contains "$OUT" "bloom-dark" "help ends with the current theme"

test_start "rebuild_delegates_to_the_theme_rebuilder"
rc="$(switch rebuild --force)"
assert_equals "0" "$rc" "rebuild exits 0"
assert_file_contains "$OUT" "rebuild-invoked --force" "arguments are forwarded to rebuild-themes.sh"

test_start "the_family_listing_works_on_the_system_bash"
# Regression: paired_families used two associative arrays. `local -A` is a
# hard error on bash 3.2 — still /bin/bash on macOS and what the macOS CI
# runner resolves — so both stayed empty and `dot theme list`, `dot theme
# family` and the picker silently offered nothing. Re-run the listing under
# /bin/bash explicitly so the regression cannot come back unnoticed.
if [[ -x /bin/bash ]]; then
  set_theme_to bloom-dark
  rc=0
  CHEZMOI_SOURCE_DIR="$SRC" DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
    PATH="$BIN:/usr/bin:/bin" \
    /bin/bash "$SCRIPT_FILE" list </dev/null >"$OUT" 2>"$ERR" || rc=$?
  cat "$ERR" >&2
  assert_equals "0" "$rc" "the listing exits 0 under $(/bin/bash -c 'echo bash ${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}')"
  assert_file_contains "$OUT" "bloom" "paired families are listed under the system bash"
  assert_file_contains "$OUT" "maui" "every paired family is listed under the system bash"
  assert_output_not_contains "invalid option" "cat '$ERR'"
else
  _fail "/bin/bash not found"
fi

# ===========================================================================
# Guards
# ===========================================================================
test_start "a_missing_data_file_is_fatal"
EMPTY_SRC="$WORK/empty-src"
mkdir -p "$EMPTY_SRC"
rc=0
CHEZMOI_SOURCE_DIR="$EMPTY_SRC" PATH="$BIN:/usr/bin:/bin" \
  "$REAL_BASH" "$SCRIPT_FILE" list >"$OUT" 2>"$ERR" || rc=$?
cat "$ERR" >&2
assert_equals "1" "$rc" "a source tree without .chezmoidata.toml is fatal"
assert_file_contains "$ERR" "Missing" "the error names the missing file"

test_start "a_missing_source_tree_is_fatal"
rc=0
HOME="$WORK/nohome" CHEZMOI_SOURCE_DIR="" PATH="$BIN:/usr/bin:/bin" \
  "$REAL_BASH" "$SCRIPT_FILE" list >"$OUT" 2>"$ERR" || rc=$?
cat "$ERR" >&2
assert_equals "1" "$rc" "no chezmoi source anywhere is fatal"
assert_file_contains "$ERR" "no dotfiles are set up in this account" "the error says what is missing"

test_start "the_legacy_chezmoi_source_location_is_honoured"
LEGACY_HOME="$WORK/legacy-home"
mkdir -p "$LEGACY_HOME/.local/share/chezmoi/.chezmoidata" "$LEGACY_HOME/.local/share/chezmoi/.theme-manifest"
printf 'theme = "bloom-dark"\n' >"$LEGACY_HOME/.local/share/chezmoi/.chezmoidata.toml"
cp "$THEMES_FILE" "$LEGACY_HOME/.local/share/chezmoi/.theme-manifest/themes.toml"
rc=0
HOME="$LEGACY_HOME" CHEZMOI_SOURCE_DIR="" DOTFILES_WALLPAPER_DIR="$WALLPAPERS" \
  PATH="$BIN:/usr/bin:/bin" \
  "$REAL_BASH" "$SCRIPT_FILE" current >"$OUT" 2>"$ERR" || rc=$?
cat "$ERR" >&2
assert_equals "0" "$rc" "the legacy chezmoi source location is found when the dotfiles dir is absent"
assert_file_contains "$OUT" "bloom-dark" "the legacy tree's theme is reported"

# launchd runs the switcher with a sparse PATH: with dot-theme-sync off PATH,
# the deployed helper in ~/.local/bin is used.
test_start "launchd_can_resolve_theme_sync"
mkdir -p "$HOME/.local/bin"
mv "$BIN/dot-theme-sync" "$HOME/.local/bin/dot-theme-sync"
: >"$SYNC_CALLS"
rc="$(switch maui-dark)"
mv "$HOME/.local/bin/dot-theme-sync" "$BIN/dot-theme-sync"
assert_equals "0 maui-dark" "$rc $(last_sync)" "the helper under ~/.local/bin applies the theme"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
