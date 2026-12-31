#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Behavioural tests for plugins/theme/libexec/apple.py: Apple system colours resolved
# to WCAG AAA, the palette pass, and the committed tmux session table.
# shellcheck disable=SC1090,SC1091,SC2034

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-theme-apple.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
CATALOG="$REPO_ROOT/defaults/.theme-manifest/themes.toml"

py() {
  PYTHONPATH="$REPO_ROOT/plugins/theme/libexec" python3 -c "import aaa, apple
$1"
}

test_start "apple_bar_labels_read_at_7_to_1_at_any_font_size"
# A phone or a zoomed-out window draws the bar small whatever the settings
# say, so it is never counted as large text.
if command -v chezmoi >/dev/null 2>&1; then
  for size in 20 12; do
    chezmoi execute-template --source "$REPO_ROOT/defaults" \
      --override-data "{\"theme\":\"maui-dark\",\"terminal_font_size\":$size}" \
      <"$REPO_ROOT/defaults/dot_config/tmux/tmux.conf.tmpl" >"$WORK/tmux-$size.conf"
  done
  assert_equals "" "$(diff "$WORK/tmux-20.conf" "$WORK/tmux-12.conf")" "the same bars"
  assert_file_contains "$WORK/tmux-20.conf" "apply-colours '#b6000b/#ffffff'"
  assert_file_contains "$WORK/tmux-20.conf" '#[fg=#ffffff,bg=#005e8b,bold] %H:%M "'
  assert_equals "0" "$(grep -c '#005e8b/' "$WORK/tmux-20.conf")" "cyan is never handed to a session"
else
  test_skip "chezmoi is not installed"
fi

test_start "apple_catalog_uses_apple_status_colours"
got="$(
  PYTHONPATH="$REPO_ROOT/plugins/theme/libexec" python3 - "$CATALOG" <<'PY'
import sys, tomllib, apple
t = tomllib.load(open(sys.argv[1], "rb"))["themes"]
print(t["maui-dark"]["ui"]["error"], t["maui-dark"]["ui"]["success"], t["maui-dark"]["ui"]["status_text"])
PY
)"
assert_equals "#ff8ac4 #30d158 #000000" "$got" "dark status blocks are Apple pink and green with black labels"

test_start "apple_pass_is_idempotent"
got="$(
  PYTHONPATH="$REPO_ROOT/plugins/theme/libexec" python3 - "$CATALOG" <<'PY'
import sys, tomllib, aaa, apple
t = tomllib.load(open(sys.argv[1], "rb"))["themes"]
once = aaa.enforce(apple.apply(t["altai-light"]))
print(aaa.enforce(apple.apply(once)) == once)
PY
)"
assert_equals "True" "$got" "a resolved palette maps to itself"

test_start "apple_generator_emits_a_complete_aaa_theme"
# The generator's TOML writer once used a fixed key list and silently dropped
# the derived roles; the emitted block must pass the audit on its own.
python3 - "$REPO_ROOT/plugins/theme/libexec" >"$WORK/gen.toml" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("et", sys.argv[1] + "/extract-theme.py")
et = importlib.util.module_from_spec(spec)
spec.loader.exec_module(et)
clusters = [((22.0, 18.0, 20.0), 500), ((55.0, 45.0, 50.0), 300), ((60.0, -20.0, -40.0), 200), ((70.0, -40.0, 30.0), 100)]
for dark in (True, False):
    theme = et.generate_theme(clusters, "gen-" + ("dark" if dark else "light"), dark)
    print(et.theme_to_toml(theme) + "\n")
PY
assert_exit_code 0 "python3 '$REPO_ROOT/plugins/theme/libexec/audit-palettes.py' '$WORK/gen.toml' >/dev/null"
assert_file_contains "$WORK/gen.toml" "on_secondary_container = "
assert_file_contains "$WORK/gen.toml" "status_text = "

print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
