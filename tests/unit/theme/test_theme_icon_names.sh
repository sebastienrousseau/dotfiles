#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# test-kind: structural
# Every source that names an icon theme names one the dotfiles ship: a theme
# that is not installed leaves the bar with no tray icons at all. And the bar
# gives its widgets a solid background: without one the theme's icon colour
# lands on the wallpaper, where it can be invisible in light or dark mode.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

ICONS="$REPO_ROOT/defaults/dot_local/share/icons"

test_start "named_icon_themes_are_shipped"
names="$(
  {
    sed -n 's/^gtk_icon = "\(.*\)"$/\1/p' \
      "$REPO_ROOT/defaults/.theme-manifest/themes.toml" \
      "$REPO_ROOT/plugins/theme/libexec/fallback-themes.toml"
    sed -n 's/^QS_ICON_THEME=//p' "$REPO_ROOT/defaults/dot_config/environment.d/90-wayland.conf"
    sed -n -e 's/^ *"iconThemeDark": "\(.*\)",\{0,1\}$/\1/p' \
      -e 's/^ *"iconThemeLight": "\(.*\)",\{0,1\}$/\1/p' \
      "$REPO_ROOT/defaults/dot_config/dms/settings.json"
  } | sort -u
)"
assert_not_empty "$names" "the sources name an icon theme"
while IFS= read -r name; do
  assert_file_exists "$ICONS/$name/index.theme" "icon theme '$name' is shipped"
done <<<"$names"

test_start "bar_widgets_have_a_solid_background"
assert_equals '"widgetTransparency": 1' \
  "$(grep -oE '"widgetTransparency": [0-9.]+' "$REPO_ROOT/defaults/dot_config/dms/settings.json" | sort -u)" \
  "every bar draws its widgets on an opaque background"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
