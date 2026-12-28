#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# GTK3's CSS parser has no nesting (`&`) and no `transform` property. Each
# one logs a theme parsing error from every GTK3 app and the portal. The
# stylesheet is rendered for a dark and a light theme and read as GTK3 reads
# it, by GTK3 itself where Python has it.
# shellcheck disable=SC1090,SC1091
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  test_start "gtk3_css"
  assert_true "true" "chezmoi not installed; skipped"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/gtk3-css.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home"

# Prints each parsing error; exits 3 without GTK3.
cat >"$WORK/parse.py" <<'PY'
import sys
try:
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk
except (ImportError, ValueError):
    sys.exit(3)
provider = Gtk.CssProvider()
provider.connect("parsing-error", lambda _, section, error: print(section.get_start_line() + 1, error.message))
try:
    provider.load_from_path(sys.argv[1])
except Exception:  # the signal has reported it
    pass
PY

for theme in maui-dark maui-light; do
  css="$WORK/$theme.css"
  printf '{"data":{"theme":"%s"}}\n' "$theme" >"$WORK/chezmoi.json"
  test_start "gtk3_css_renders_for_$theme"
  err="$(HOME="$WORK/home" chezmoi --config "$WORK/chezmoi.json" --source "$REPO_ROOT" --destination "$WORK/home" \
    --cache "$WORK/cache" --persistent-state "$WORK/state.db" execute-template \
    <"$REPO_ROOT/defaults/dot_config/gtk-3.0/gtk.css.tmpl" 2>&1 >"$css")"
  assert_equals "" "$err" "without an error"
  assert_file_contains "$css" "button:hover {" "to a stylesheet"

  test_start "gtk3_css_uses_what_gtk3_has_for_$theme"
  assert_equals "" "$(grep -nE '&|^[[:space:]]*transform[[:space:]]*:' "$css")" "no nested selector, no transform"
  rc=0
  errors="$(GTK_A11Y=none NO_AT_BRIDGE=1 python3 "$WORK/parse.py" "$css" 2>/dev/null)" || rc=$?
  [[ "$rc" -eq 3 ]] || assert_equals "0|" "$rc|$errors" "GTK3 reads all of it"
done

print_summary
