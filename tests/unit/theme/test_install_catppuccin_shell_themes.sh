#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/theme/install-catppuccin-themes.sh shell: installs the GNOME Shell
# themes from the cloned catppuccin/gnome tree into ~/.themes, and warns
# only when GNOME's User Themes extension is missing. Runs with a stub git
# (the clone is a local tree) and a stub gnome-extensions, in a fresh HOME.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

INSTALLER="$REPO_ROOT/scripts/theme/install-catppuccin-themes.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/catppuccin.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
dot_fixture_basebin "$WORK/base"
mkdir -p "$WORK/stubs"
# The coverage runner's tracing, when it is on: env -i would drop it.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
# git clone URL DIR: a tree with one shell theme.
cat >"$WORK/stubs/git" <<'EOF'
#!/bin/sh
[ "$1" = clone ] && mkdir -p "$3/themes/Catppuccin-Mocha/gnome-shell" &&
  printf 'stage {}\n' >"$3/themes/Catppuccin-Mocha/gnome-shell/gnome-shell.css"
exit 0
EOF
chmod +x "$WORK/stubs/git"

# install EXTENSIONS: run `shell` with gnome-extensions listing EXTENSIONS.
# Sets HOME_DIR and OUT.
install() {
  HOME_DIR="$(mktemp -d "$WORK/home.XXXXXX")"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$1" >"$WORK/stubs/gnome-extensions"
  chmod +x "$WORK/stubs/gnome-extensions"
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$HOME_DIR" \
    PATH="$WORK/stubs:$WORK/base" bash "$INSTALLER" shell 2>&1)" || true
}

test_start "user_themes_present_no_warning"
install "user-theme@gnome-shell-extensions.gcampax.github.com"
assert_equals "absent" "$([[ "$OUT" == *"User Themes extension not found"* ]] && echo present || echo absent)" "no warning"
assert_file_exists "$HOME_DIR/.themes/Catppuccin-Mocha/gnome-shell/gnome-shell.css" "the theme is installed"

test_start "user_themes_missing_warns"
install "dash-to-dock@micxgx.gmail.com"
assert_contains "User Themes extension not found" "$OUT" "warns"
assert_file_exists "$HOME_DIR/.themes/Catppuccin-Mocha/gnome-shell/gnome-shell.css" "and still installs the theme"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
