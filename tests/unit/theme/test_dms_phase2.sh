#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Unit tests for Phase 2 DMS/niri enhancements:
#   - _dms_terminals_always_dark (bin/dot-theme-sync)
#   - _dms_link_browser_css (bin/dot-theme-sync)
#   - defaults/dot_config/dms/plugin_settings.json
#   - defaults/dot_config/matugen/templates/{waybar.css,fuzzel.ini}
#   - niri_perf_mode support in defaults/dot_config/niri/config.kdl.tmpl
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dms-phase2.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FUNC_FILE="$WORK/dms_phase2_funcs.sh"
{
  awk '/^_dms_terminals_always_dark\(\) \{/,/^}$/' "$REPO_ROOT/bin/dot-theme-sync"
  echo
  awk '/^_dms_link_browser_css\(\) \{/,/^}$/' "$REPO_ROOT/bin/dot-theme-sync"
} >"$FUNC_FILE"
assert_true "[[ -s '$FUNC_FILE' ]]" "extracted Phase 2 helpers"
source "$FUNC_FILE"

test_start "dms_terminals_always_dark_honors_env_and_settings"
SETTINGS_ON="$WORK/on.json"
SETTINGS_OFF="$WORK/off.json"
printf '{"terminalsAlwaysDark": true}\n' >"$SETTINGS_ON"
printf '{"terminalsAlwaysDark": false}\n' >"$SETTINGS_OFF"

assert_true "_dms_terminals_always_dark '$SETTINGS_ON'" "true when settings enables terminalsAlwaysDark"
assert_false "_dms_terminals_always_dark '$SETTINGS_OFF'" "false when settings disables terminalsAlwaysDark"
assert_false "_dms_terminals_always_dark '$WORK/missing.json'" "false when settings file missing"
assert_true "DOT_TERMINALS_ALWAYS_DARK=1 _dms_terminals_always_dark '$SETTINGS_OFF'" "env=1 overrides false setting"
assert_false "DOT_TERMINALS_ALWAYS_DARK=0 _dms_terminals_always_dark '$SETTINGS_ON'" "env=0 overrides true setting"

test_start "dms_link_browser_css_is_idempotent_and_safe"
CSS="$WORK/firefox.css"
PROFILE="$WORK/profile"
assert_false "_dms_link_browser_css '$CSS' '$PROFILE'" "no-op when CSS and profile missing"
printf '/* dms */\n' >"$CSS"
mkdir -p "$PROFILE"
assert_true "_dms_link_browser_css '$CSS' '$PROFILE'" "links CSS into profile chrome/userChrome.css"
USER_CHROME="$PROFILE/chrome/userChrome.css"
assert_file_exists "$USER_CHROME" "userChrome.css created"
assert_file_contains "$USER_CHROME" "@import url(\"file://$CSS\");" "contains file import"
assert_true "_dms_link_browser_css '$CSS' '$PROFILE'" "second call succeeds idempotently"
count="$(grep -cF "$CSS" "$USER_CHROME")"
assert_equals "1" "$count" "import line is not duplicated"

test_start "dms_plugin_settings_and_matugen_fallback_templates_valid"
PLUGINS="$REPO_ROOT/defaults/dot_config/dms/plugin_settings.json"
assert_file_exists "$PLUGINS" "plugin_settings.json exists"
python3 -c "import json, sys; d=json.load(open(sys.argv[1])); assert d['dankBatteryAlerts']['enabled'] is True; assert 'powerUsagePlugin' in d; assert 'emojiLauncher' in d" "$PLUGINS"
assert_equals 0 $? "plugin_settings.json parses with expected defaults"

WAYBAR="$REPO_ROOT/defaults/dot_config/matugen/templates/waybar.css"
FUZZEL="$REPO_ROOT/defaults/dot_config/matugen/templates/fuzzel.ini"
assert_file_contains "$WAYBAR" "@define-color accent" "waybar template defines accent"
assert_file_contains "$FUZZEL" "[colors]" "fuzzel template defines colors section"

test_start "niri_template_supports_perf_mode_toggle"
NIRI_TMPL="$REPO_ROOT/defaults/dot_config/niri/config.kdl.tmpl"
assert_file_contains "$NIRI_TMPL" "niri_perf_mode" "config.kdl.tmpl checks niri_perf_mode"
assert_file_contains "$NIRI_TMPL" "if \$perfMode" "shadow block toggles off in perf mode"
assert_file_contains "$NIRI_TMPL" "if not \$perfMode" "blur blocks skip in perf mode"

test_summary
