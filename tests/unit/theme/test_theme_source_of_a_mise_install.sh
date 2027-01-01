#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# With the dotfiles installed by mise, ~/.dotfiles is at most an old checkout.
# The theme scripts took it all the same, and gave chezmoi files from outside
# its source: the change from dark to light failed on every such machine.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-theme-source.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
INSTALL="$H/.local/share/mise/installs/github-sebastienrousseau-dotfiles/9.9.9"
mkdir -p "$INSTALL/scripts" "$H/.dotfiles/defaults" "$H/.local/share/chezmoi" "$WORK/other" "$WORK/checkout"
source "$REPO_ROOT/lib/dot/source-tree.sh"

# tree OWN [NAME=value...]: the folder that a script in OWN reads.
tree() { env -u DOTFILES_DIR -u CHEZMOI_SOURCE_DIR HOME="$H" "${@:2}" "$BASH" -c 'source "$1"; dot_source_tree "$2"' _ "$REPO_ROOT/lib/dot/source-tree.sh" "$1"; }

test_start "a_mise_install_reads_itself"
assert_equals "$INSTALL" "$(tree "$INSTALL")" "and not the old ~/.dotfiles"
assert_equals "$WORK/other" "$(tree "$INSTALL" CHEZMOI_SOURCE_DIR="$WORK/other")" "unless chezmoi names another"
assert_equals "$WORK/other" "$(tree "$INSTALL" DOTFILES_DIR="$WORK/other")" "or the user does"

test_start "a_checkout_reads_the_folder_it_read_before"
assert_equals "$H/.dotfiles" "$(tree "$WORK/checkout")" "~/.dotfiles first"
rm -r "$H/.dotfiles"
assert_equals "$H/.local/share/chezmoi" "$(tree "$WORK/checkout")" "then chezmoi's own"
rm -r "$H/.local/share/chezmoi"
assert_exit_code 1 "tree '$WORK/checkout'"

test_start "the_theme_scripts_of_a_mise_install_read_its_themes"
mkdir -p "$INSTALL/plugins/theme"
trace_copy "$REPO_ROOT/plugins/theme/libexec" "$INSTALL/plugins/theme/libexec"
trace_copy "$REPO_ROOT/lib" "$INSTALL/"
trace_copy "$REPO_ROOT/bin" "$INSTALL/"
trace_copy "$REPO_ROOT/.chezmoiroot" "$INSTALL/"
mkdir -p "$INSTALL/defaults/.theme-manifest" "$H/.dotfiles/defaults/.theme-manifest"
for d in "$INSTALL" "$H/.dotfiles"; do
  printf 'defaults\n' >"$d/.chezmoiroot"
  printf 'theme = "maui-dark"\n' >"$d/defaults/.chezmoidata.toml"
done
printf '[themes.installed-dark]\n[themes.installed-light]\n' >"$INSTALL/defaults/.theme-manifest/themes.toml"
printf '[themes.outdated-dark]\n[themes.outdated-light]\n' >"$H/.dotfiles/defaults/.theme-manifest/themes.toml"
out="$(env -u DOTFILES_DIR -u CHEZMOI_SOURCE_DIR HOME="$H" NO_COLOR=1 bash "$INSTALL/plugins/theme/libexec/switch.sh" list </dev/null 2>&1)"
assert_contains "installed" "$out" "dot theme list has the installed themes"
assert_false "[[ \"\$out\" == *outdated* ]]" "and none of the old checkout's"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
