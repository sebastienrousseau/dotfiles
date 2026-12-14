#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Unit tests for Phase 2 DMS/niri enhancements (the shell helpers are
# run by test_theme_dms.sh):
#   - defaults/dot_config/dms/plugin_settings.json
#   - defaults/dot_config/matugen/templates/{waybar.css,fuzzel.ini}
#   - niri_perf_mode support in defaults/dot_config/niri/config.kdl.tmpl
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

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
