#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot theme font list` (plugins/theme/libexec/fonts/list-fonts.sh): the monospaced and Nerd
# Fonts, and whether the configured one is among them.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
field() { jq -r "$1" <<<"$OUT"; }

test_start "nothing_can_say"
SANDBOX_ENV=(_DOT_PLATFORM_ID=linux)
sandbox_dot theme font list --json
assert_equals "1" "$RC" "no fc-list is exit 1"
assert_equals "valid" "$(sandbox_valid theme-fonts.v1.schema.json)" "valid"
assert_equals "null null" "$(field '"\(.configured_installed) \(.fonts)"')" "unknown, not none"
want="$(field .configured)"

test_start "fontconfig"
sandbox_stub fc-list <<'EOF'
if [ "$1" = :spacing=mono ]; then echo "Mono One,Mono One Light"; exit; fi
echo "Sans Two"
[ ! -f "$WORK/nerd" ] || cat "$WORK/nerd"
EOF
sandbox_dot theme font list --json
assert_equals "0" "$RC" "exit 0"
assert_equals "false Mono One" "$(field '"\(.configured_installed) \([.fonts[].family] | join(","))"')" "monospaced only; the configured one is missing"
sandbox_dot theme font list
assert_contains "dot theme font install" "$OUT" "it says how to get it"
echo "$want" >"$WORK/nerd"
sandbox_dot theme font list --json
assert_equals "valid" "$(sandbox_valid theme-fonts.v1.schema.json)" "valid"
assert_equals "true true" "$(field '"\(.configured_installed) \(.fonts[] | select(.family != "Mono One") | .nerd_font)"')" "and here it is there"
sandbox_stub fc-list <<'EOF'
exit 1
EOF
sandbox_dot theme font list
assert_equals "1" "$RC" "an fc-list that fails"
assert_contains "unknown" "$OUT" "is unknown"
sandbox_unstub fc-list

test_start "macos_folders"
SANDBOX_ENV=(_DOT_PLATFORM_ID=macos DOT_FONTS="$WORK/fonts")
sandbox_dot theme font list --json
assert_equals "false 0" "$(field '"\(.configured_installed) \(.fonts | length)"')" "empty folders: none"
mkdir -p "$SANDBOX_HOME/Library/Fonts"
touch "$SANDBOX_HOME/Library/Fonts/${want// /}-Bold.ttf" "$SANDBOX_HOME/Library/Fonts/${want// /}-Regular.ttf"
sandbox_dot theme font list --json
assert_equals "true 1" "$(field '"\(.configured_installed) \(.fonts | length)"')" "one family from two files"
sandbox_dot theme font list extra
assert_equals "64" "$RC" "an argument it does not take"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
