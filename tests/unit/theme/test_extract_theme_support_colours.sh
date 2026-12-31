#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The secondary and tertiary colours extract-theme.py gives a wallpaper:
# its own next colours when they differ enough, invented ones when not.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

EXTRACT="$REPO_ROOT/plugins/theme/libexec/extract-theme.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat >"$WORK/support.py" <<'PY'
"""support.py <extract-theme.py> dark|light <hex>:<population>...: the
accent, the secondary and the tertiary, and the least distance between two."""
import importlib.util
import itertools
import pathlib
import sys

script = pathlib.Path(sys.argv[1])
sys.path.insert(0, str(script.parent))
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("extract_theme", script)
theme = importlib.util.module_from_spec(spec)
spec.loader.exec_module(theme)

is_dark = sys.argv[2] == "dark"
clusters = []
for word in sys.argv[3:]:
    colour, population = word.split(":")
    rgb = (int(colour[i:i + 2], 16) for i in (0, 2, 4))
    clusters.append((theme.rgb_to_lab(*rgb), int(population)))
accent_lab, accent = theme._compute_accent(clusters, is_dark)
colours = (accent, *theme._compute_support_colours(clusters, accent_lab, is_dark))
labs = [theme.rgb_to_lab(*rgb) for rgb in colours]
apart = min(theme.lab_distance(a, b) for a, b in itertools.combinations(labs, 2))
print(*(theme.rgb_to_hex(*rgb) for rgb in colours), "apart" if apart >= 18 else "close")
PY
support() { python3 "$WORK/support.py" "$EXTRACT" "$@"; }

test_start "extract_theme_takes_the_wallpapers_next_colours"
assert_equals "#97aeff #fc673f #53d869 apart" "$(support dark 2060c0:50 c04020:30 20a040:20 808080:90)" "by size and chroma; grey is no colour"
assert_equals "#0053b3 #aa1a00 #006420 apart" "$(support light 2060c0:50 c04020:30 20a040:20 808080:90)" "deep blocks on a light theme"

test_start "extract_theme_skips_a_shade_of_a_colour_it_has"
assert_equals "#97aeff #fc673f #53d869 apart" "$(support dark 2060c0:50 2464c4:40 1c5cbc:35 c04020:10 20a040:5)" "two more blues are passed over"

test_start "extract_theme_invents_what_the_wallpaper_lacks"
assert_equals "#97aeff #fc673f #01d99b apart" "$(support dark 2060c0:50 c04020:30)" "the third from the second"
assert_equals "#97aeff #ff9d79 #62e0b3 apart" "$(support dark 2060c0:50)" "both from the accent"
assert_equals "#734f00 #005d5e #822ca4 apart" "$(support light 705010:50)" "on a light theme too"
assert_equals "#005c85 #ae023d #196411 apart" "$(support light 808080:50 7f8081:9)" "for a grey wallpaper"
assert_equals "#fb8fb2 #a4cd4f #7dd7ff apart" "$(support dark 000000:50)" "and a black one"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
