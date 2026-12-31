#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Structural & schema contract tests for DMS, matugen, and niri dotfiles sync.
# Verifies JSON/TOML/KDL integrity, feature-flag gating, and palette tokens.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

DMS_DIR="$REPO_ROOT/defaults/dot_config/dms"
MATUGEN_DIR="$REPO_ROOT/defaults/dot_config/matugen"
NIRI_TMPL="$REPO_ROOT/defaults/dot_config/niri/config.kdl.tmpl"
IGNORE_TMPL="$REPO_ROOT/defaults/.chezmoiignore.tmpl"

test_start "dms_json_configs_exist_and_parse"
for file in settings.json clsettings.json plugins.lock.json; do
  assert_file_exists "$DMS_DIR/$file" "defaults/dot_config/dms/$file exists"
  python3 -c "import json, sys; json.load(open(sys.argv[1]))" "$DMS_DIR/$file"
  assert_equals 0 $? "$file is valid JSON"
done

test_start "dms_settings_preserves_dynamic_theme_and_clipboard_contract"
python3 - "$DMS_DIR/settings.json" "$DMS_DIR/clsettings.json" "$DMS_DIR/plugins.lock.json" <<'PY'
import json, sys
settings = json.load(open(sys.argv[1]))
cl = json.load(open(sys.argv[2]))
lock = json.load(open(sys.argv[3]))
assert settings["currentThemeName"] == "dynamic", settings.get("currentThemeName")
assert settings["currentThemeCategory"] == "dynamic", settings.get("currentThemeCategory")
assert "matugenScheme" in settings
assert "maxHistory" in cl and isinstance(cl["maxHistory"], int)
assert "lockfileVersion" in lock
PY
assert_equals 0 $? "DMS JSON contracts hold"

test_start "matugen_config_and_niri_template_are_valid"
assert_file_exists "$MATUGEN_DIR/config.toml" "matugen config.toml exists"
assert_file_exists "$MATUGEN_DIR/templates/niri.kdl" "matugen niri.kdl template exists"
python3 -c "import tomllib, sys; d=tomllib.load(open(sys.argv[1],'rb')); assert 'niri' in d['templates']" "$MATUGEN_DIR/config.toml"
assert_equals 0 $? "matugen config.toml parses and defines templates.niri"
assert_file_contains "$MATUGEN_DIR/templates/niri.kdl" "focus-ring" "niri.kdl styles focus-ring"
assert_file_contains "$MATUGEN_DIR/templates/niri.kdl" "tab-indicator" "niri.kdl styles tab-indicator"
assert_file_contains "$MATUGEN_DIR/templates/niri.kdl" "insert-hint" "niri.kdl styles insert-hint"
assert_file_contains "$MATUGEN_DIR/templates/niri.kdl" "recent-windows" "niri.kdl styles recent-windows"

test_start "niri_template_gates_dms_includes_and_themes_all_indicators"
assert_file_contains "$NIRI_TMPL" "tab-indicator" "config.kdl.tmpl defines tab-indicator"
assert_file_contains "$NIRI_TMPL" "insert-hint" "config.kdl.tmpl defines insert-hint"
assert_file_contains "$NIRI_TMPL" "recent-windows" "config.kdl.tmpl defines recent-windows"
assert_file_contains "$NIRI_TMPL" 'if .features.dms' "DMS includes are gated by features.dms"
assert_file_contains "$NIRI_TMPL" 'include optional=true "dms/wpblur.kdl"' "overview wallpaper blur rule included"
assert_file_contains "$NIRI_TMPL" "background-effect" "niri 26.04 background-effect blur enabled"
assert_file_contains "$NIRI_TMPL" 'spawn-at-startup "niri-dynamic-rules"' "dynamic popup watcher autostarted"
assert_file_contains "$NIRI_TMPL" 'dms" "ipc" "call" "theme" "toggle' "DMS theme toggle keybind present"
assert_file_contains "$NIRI_TMPL" 'dms" "ipc" "call" "night" "toggle' "DMS night toggle keybind present"
assert_file_contains "$NIRI_TMPL" 'dms" "ipc" "call" "color-picker" "openInstant' "DMS color-picker keybind present"
assert_file_contains "$NIRI_TMPL" 'dms" "ipc" "call" "scratchpad" "toggle' "DMS scratchpad toggle keybind present"
assert_file_contains "$NIRI_TMPL" 'dms" "ipc" "call" "outputs" "cycleProfile' "DMS output profile keybind present"
assert_false "grep -qF 'include \"dms/colors.kdl\"' '$NIRI_TMPL'" "chezmoi retains niri color ownership"

test_start "chezmoiignore_gates_dms_matugen_and_niri_dynamic_rules"
assert_file_contains "$IGNORE_TMPL" ".config/dms" "chezmoiignore gates .config/dms"
assert_file_contains "$IGNORE_TMPL" ".config/matugen" "chezmoiignore gates .config/matugen"
assert_file_contains "$IGNORE_TMPL" "and .features.linux_desktop .features.dms" "chezmoiignore requires linux_desktop and dms"
assert_file_contains "$IGNORE_TMPL" ".local/bin/niri-dynamic-rules" "chezmoiignore gates niri-dynamic-rules"

if command -v chezmoi >/dev/null 2>&1; then
  test_start "chezmoiignore_excludes_dms_on_headless_linux_by_default"
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/dms-ignore.XXXXXX")"
  trap 'rm -rf "$WORK"' EXIT
  : >"$WORK/chezmoi.toml"
  headless_out="$(HOME="$WORK" XDG_CONFIG_HOME="$WORK/.config" chezmoi execute-template \
    --config "$WORK/chezmoi.toml" -S "$REPO_ROOT/defaults" \
    --override-data '{"chezmoi":{"os":"linux"},"features":{"linux_desktop":false,"dms":true}}' \
    <"$IGNORE_TMPL")"
  assert_contains ".config/dms/**" "$headless_out" "headless Linux ignores .config/dms"
  assert_contains ".config/matugen/**" "$headless_out" "headless Linux ignores .config/matugen"

  desktop_out="$(HOME="$WORK" XDG_CONFIG_HOME="$WORK/.config" chezmoi execute-template \
    --config "$WORK/chezmoi.toml" -S "$REPO_ROOT/defaults" \
    --override-data '{"chezmoi":{"os":"linux"},"features":{"linux_desktop":true,"dms":true}}' \
    <"$IGNORE_TMPL")"
  assert_not_contains ".config/dms/**" "$desktop_out" "Linux desktop with dms=true deploys .config/dms"
fi

test_summary
