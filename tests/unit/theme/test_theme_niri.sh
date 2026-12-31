#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# plugins/theme/libexec/sync/niri.sh: the niri target of dot-theme-sync. A managed
# config.kdl is recognised through `chezmoi managed`; an unmanaged one is
# rendered from the template, or declined with a note, never fatally.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/theme-niri.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK/tmp"
mkdir -p "$TMPDIR" "$WORK/src/dot_config/niri" "$WORK/home/.config/niri"
CHEZMOI_SRC="$WORK/src"
TARGET="$WORK/home/.config/niri/config.kdl"
TEMPLATE="$CHEZMOI_SRC/dot_config/niri/config.kdl.tmpl"
NOTES="$WORK/notes"
_skip() { printf '%s: %s\n' "$1" "$2" >>"$NOTES"; }
# chezmoi stand-in: FAKE_MANAGED lists managed targets; FAKE_RENDER_RC is
# the execute-template exit status; a render echoes its input plus a mark.
chezmoi() {
  case "$1" in
    managed) printf '%s\n' "${FAKE_MANAGED:-}" ;;
    execute-template)
      cat
      printf '# rendered\n'
      return "${FAKE_RENDER_RC:-0}"
      ;;
    *) return 2 ;;
  esac
}
# niri stand-in: FAKE_VALIDATE_RC is the `niri validate -c` exit status.
niri() {
  [[ "$1 $2" == "validate -c" && -f "$3" ]] || return 2
  return "${FAKE_VALIDATE_RC:-0}"
}
source "$REPO_ROOT/plugins/theme/libexec/sync/niri.sh"

test_start "niri_managed_only_when_chezmoi_lists_the_target"
FAKE_MANAGED="$TARGET"
assert_true "_theme_niri_managed '$TARGET'" "listed target is managed"
FAKE_MANAGED="$WORK/home/.config/niri/other.kdl"
assert_false "_theme_niri_managed '$TARGET'" "another path listed does not count"
FAKE_MANAGED=""
assert_false "_theme_niri_managed '$TARGET'" "nothing listed: not managed"
FAKE_MANAGED="$TARGET"$'\n'"$(printf '/a/managed/file/%s\n' {1..20000})"
(
  set -o pipefail
  _theme_niri_managed "$TARGET"
)
assert_equals 0 "$?" "first of a long list: managed"

test_start "niri_unmanaged_config_is_rendered_from_the_template"
: >"$NOTES"
printf 'old\n' >"$TARGET"
printf 'theme {{ .theme }}\n' >"$TEMPLATE"
_theme_render_niri_template "$TARGET"
assert_equals 0 $? "render succeeds"
assert_equals $'theme {{ .theme }}\n# rendered' "$(cat "$TARGET")" "the rendered template replaces the file"
assert_equals "" "$(cat "$NOTES")" "nothing to note"
assert_equals "config.kdl" "$(ls -A "${TARGET%/*}")" "no temp file left behind"

test_start "niri_without_a_template_is_declined_with_a_note"
: >"$NOTES"
rm "$TEMPLATE"
printf 'hand kept\n' >"$TARGET"
_theme_render_niri_template "$TARGET"
assert_equals 1 $? "declined"
assert_equals "hand kept" "$(cat "$TARGET")" "the file is untouched"
assert_contains "no template to render" "$(cat "$NOTES")" "the note says why"

test_start "niri_render_failure_is_declined_and_leaves_the_file"
: >"$NOTES"
printf 'theme\n' >"$TEMPLATE"
printf 'hand kept\n' >"$TARGET"
FAKE_RENDER_RC=1 _theme_render_niri_template "$TARGET"
assert_equals 1 $? "declined"
assert_equals "hand kept" "$(cat "$TARGET")" "a failed render does not touch the file"
assert_contains "did not render" "$(cat "$NOTES")" "the note says why"
assert_equals "config.kdl" "$(ls -A "${TARGET%/*}")" "the temp file is removed"

test_start "niri_render_that_fails_validate_leaves_the_file"
: >"$NOTES"
printf 'theme\n' >"$TEMPLATE"
printf 'hand kept\n' >"$TARGET"
FAKE_VALIDATE_RC=1 _theme_render_niri_template "$TARGET"
assert_equals 1 $? "declined"
assert_equals "hand kept" "$(cat "$TARGET")" "an invalid render does not touch the file"
assert_contains "failed niri validate" "$(cat "$NOTES")" "the note says why"
assert_equals "config.kdl" "$(ls -A "${TARGET%/*}")" "the temp file is removed"

test_start "niri_absent_renders_without_validating"
: >"$NOTES"
printf 'theme\n' >"$TEMPLATE"
printf 'old\n' >"$TARGET"
unset -f niri
mkdir -p "$WORK/bin"
for tool in dirname mktemp mv rm cat; do ln -s "$(command -v "$tool")" "$WORK/bin/$tool"; done
PATH="$WORK/bin" _theme_render_niri_template "$TARGET"
assert_equals 0 $? "render succeeds without niri"
assert_equals $'theme\n# rendered' "$(cat "$TARGET")" "the rendered template replaces the file"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
