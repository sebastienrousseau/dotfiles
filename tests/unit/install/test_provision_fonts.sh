#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install/provision/run_onchange_50-install-fonts.sh: where it installs on
# each system, where it finds the libraries that verify the download, and
# that a failed download is not recorded as installed.
# test_install_fonts_archive_safety.sh covers what an archive may hold.
#
# curl serves an archive built here, under the names of the release.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-fonts.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
SYS="$(host_path_without "$WORK/sys" curl uname fc-cache chezmoi)"
FONTS=install/provision/run_onchange_50-install-fonts.sh

# The release: one font in each archive (gzip under the .tar.xz name; tar
# tells them apart by content) and the checksum file.
REL="$WORK/release"
mkdir -p "$REL" "$WORK/pkg"
for font in JetBrainsMono NerdFontsSymbolsOnly; do
  echo "$font" >"$WORK/pkg/$font-Regular.ttf"
  tar -czf "$REL/$font.tar.xz" -C "$WORK/pkg" "$font-Regular.ttf"
done
(
  cd "$REL" || exit 1
  if command -v sha256sum >/dev/null 2>&1; then sha256sum ./*.xz; else shasum -a 256 ./*.xz; fi |
    sed 's|\./||' >SHA-256.txt
)

# new_case OS: a home in H and the stubs of a machine running OS in BIN.
CASES=0
new_case() {
  CASES=$((CASES + 1))
  H="$WORK/home$CASES" BIN="$WORK/bin$CASES" CALLS="$WORK/calls$CASES" SERVED="$REL"
  mkdir -p "$H" "$BIN"
  : >"$CALLS"
  stub uname "echo $1"
  stub fc-cache 'echo "fc-cache $*" >>"$CALLS"'
  stub curl '
while [[ $# -gt 0 ]]; do
  case "$1" in -o) out="$2"; shift ;; https://*) url="$1" ;; esac
  shift
done
echo "$url" >>"$CALLS"
[[ -f "$SERVED/${url##*/}" ]] || exit 22
cp "$SERVED/${url##*/}" "$out"'
}

# stub <name> <body>: a command in the case's bin.
stub() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"
  chmod +x "$BIN/$1"
}

# install_fonts DIR [VAR=VALUE...]: run the script from DIR by its relative
# path; output in OUT, status in RC.
install_fonts() {
  local dir="$1"
  shift
  RC=0
  OUT="$(cd "$dir" && env -u DOTFILES_SOURCE_DIR -u DOTFILES_SILENT -u DOTFILES_JSON_LOG HOME="$H" \
    CALLS="$CALLS" SERVED="$SERVED" PATH="$BIN:$SYS" "$@" bash "$FONTS" 2>&1 </dev/null)" || RC=$?
}

test_start "fonts_on_linux"
new_case Linux
install_fonts "$REPO_ROOT"
D="$H/.local/share/fonts"
assert_equals "0" "$RC" "run by hand from the checkout, it succeeds"
assert_equals "JetBrainsMono NerdFontsSymbolsOnly" "$(cat "$D"/*.ttf | paste -sd' ' -)" "both fonts are in ~/.local/share/fonts"
assert_contains "for Linux..." "$OUT" "it names the system"
assert_contains "Nerd Fonts installed successfully!" "$OUT" "and the end"
assert_contains "Updating font cache" "$OUT" "the font cache is refreshed"
assert_contains "fc-cache -f $D" "$(cat "$CALLS")" "for that directory"

test_start "fonts_are_installed_once"
: >"$CALLS"
install_fonts "$REPO_ROOT"
assert_equals "0" "$RC" "a second run succeeds"
assert_contains "already installed. Skipping." "$OUT" "and says why it does nothing"
assert_equals "" "$(cat "$CALLS")" "nothing is downloaded"

test_start "fonts_on_macos"
new_case Darwin
install_fonts "$REPO_ROOT"
assert_equals "0" "$RC" "it succeeds"
assert_equals "JetBrainsMono NerdFontsSymbolsOnly" "$(cat "$H/Library/Fonts"/*.ttf | paste -sd' ' -)" "both fonts are in ~/Library/Fonts"
assert_contains "for macOS..." "$OUT" "it names the system"

test_start "fonts_silent"
new_case Linux
install_fonts "$REPO_ROOT" DOTFILES_SILENT=1
assert_equals "0|" "$RC|$OUT" "DOTFILES_SILENT=1 prints nothing"
assert_file_exists "$H/.local/share/fonts/JetBrainsMono-Regular.ttf" "and installs"

test_start "windows_only_variants_are_left_out"
new_case Linux
SERVED="$WORK/variants" D="$H/.local/share/fonts"
mkdir -p "$SERVED" "$D" "$WORK/cwd/install"
cp "$REL/NerdFontsSymbolsOnly.tar.xz" "$SERVED"
echo variant >"$WORK/pkg/JetBrains Mono Windows Compatible.ttf"
tar -czf "$SERVED/JetBrainsMono.tar.xz" -C "$WORK/pkg" JetBrainsMono-Regular.ttf "JetBrains Mono Windows Compatible.ttf"
(
  cd "$SERVED" || exit 1
  if command -v sha256sum >/dev/null 2>&1; then sha256sum ./*.xz; else shasum -a 256 ./*.xz; fi | sed 's|\./||' >SHA-256.txt
)
ln -s "$REPO_ROOT/install/provision" "$WORK/cwd/install/provision"
echo mine | tee "$D/Hack Windows Compatible.ttf" "$D/About Windows" >"$WORK/cwd/Compatible.ttf"
install_fonts "$WORK/cwd" DOTFILES_SOURCE_DIR="$REPO_ROOT"
assert_equals "0" "$RC" "the fonts are installed"
assert_file_exists "$D/JetBrainsMono-Regular.ttf" "the font is there"
assert_file_not_exists "$D/JetBrains Mono Windows Compatible.ttf" "its Windows variant is not"
assert_file_exists "$D/Hack Windows Compatible.ttf" "a font the user had stays, whatever its name"
assert_file_exists "$D/About Windows" "and so does any other file"
assert_file_exists "$WORK/cwd/Compatible.ttf" "nothing in the current directory is touched"

test_start "a_failed_download_is_not_recorded"
new_case Linux
SERVED="$WORK/half"
mkdir -p "$SERVED"
cp "$REL/JetBrainsMono.tar.xz" "$REL/SHA-256.txt" "$SERVED"
install_fonts "$REPO_ROOT"
assert_equals "1" "$RC" "one font that is missing fails the run"
assert_contains "[ERROR] Nerd Fonts install failed; nothing recorded" "$OUT" "and says so"
assert_file_not_exists "$H/.local/share/fonts/.nerd-fonts-version" "the next run tries again"

# A script outside a checkout, as chezmoi runs it: a directory that has only
# install/provision, so the libraries come from the source tree it is told.
ALONE="$WORK/alone"
mkdir -p "$ALONE/install"
ln -s "$REPO_ROOT/install/provision" "$ALONE/install/provision"

test_start "the_libraries_come_from_the_named_source"
new_case Linux
install_fonts "$ALONE" DOTFILES_SOURCE_DIR="$REPO_ROOT/defaults"
assert_equals "0" "$RC" "chezmoi's source directory leads to the libraries"

test_start "the_libraries_come_from_chezmoi_s_source"
new_case Linux
stub chezmoi "[[ \"\$1\" != source-path ]] || echo '$REPO_ROOT/defaults'"
install_fonts "$ALONE"
assert_equals "0" "$RC" "chezmoi is asked when nothing else is known"
assert_file_exists "$H/.local/share/fonts/JetBrainsMono-Regular.ttf" "and the fonts are installed"

test_start "no_libraries_no_download"
new_case Linux
install_fonts "$ALONE"
assert_equals "1" "$RC" "without them the script fails"
assert_contains "verified-download.sh not found; refusing unverified font installation" "$OUT" "and says why"
assert_equals "" "$(cat "$CALLS")" "before any download"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
