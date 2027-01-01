#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# wallpaper-rotate.sh (dot theme wallpaper rotate) in a sandbox: which
# picture it takes, which setter gets it, and how often. uname, sleep and
# every setter are stubs that log their arguments.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

ROTATE="$REPO_ROOT/plugins/theme/libexec/wallpaper-rotate.sh"
REAL_BASH="$(command -v bash)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-rotate.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
SYS="$(host_path_without "$WORK/sys" uname sleep shuf gsettings swaybg pkill feh osascript)"
CALLS="$WORK/calls"
WALLS="$WORK/walls"

# setup [PICTURE...]: an empty stub set and a folder with these pictures.
setup() {
  rm -rf "${WORK:?}/stubs" "${WORK:?}/walls" "${WORK:?}/calls"
  mkdir -p "$WORK/stubs" "$WALLS"
  : >"$CALLS"
  local f
  for f in "$@"; do : >"$WALLS/$f"; done
  stub uname 'echo Linux'
}
# stub NAME BODY: a command that logs its arguments, then runs BODY.
stub() {
  printf '#!%s\n[[ %s == uname ]] || echo "%s $*" >>"%s"\n%s\n' "$REAL_BASH" "$1" "$1" "$CALLS" "$2" >"$WORK/stubs/$1"
  chmod +x "${WORK:?}/stubs/$1"
}
# LIMIT is a time limit for the endless run; it also ends what a run leaves
# in the background, so the runs that show one picture go without.
rotate() {
  RC=0
  OUT="$(PATH="$WORK/stubs:$SYS" DOTFILES_WALLPAPER_DIR="$WALLS" \
    ${LIMIT:+run_with_timeout "$LIMIT"} "$REAL_BASH" "$ROTATE" "$@" </dev/null 2>&1)" || RC=$?
}
BG="gsettings set org.gnome.desktop.background"

test_start "a_missing_wallpaper_folder_is_an_error"
setup
rmdir "$WALLS"
rotate --once
assert_equals 1 "$RC" "exit status"
assert_equals "Wallpaper directory not found: $WALLS" "$OUT" "the folder is named"

test_start "a_folder_without_pictures_for_the_mode_is_an_error"
setup sea-light.jpg
rotate --once --dark
assert_equals 1 "$RC" "exit status"
assert_equals "No dark wallpapers found in $WALLS" "$OUT" "the mode and the folder are named"

test_start "an_interval_without_a_value_is_an_error"
for args in "--interval" "--once --interval"; do
  # shellcheck disable=SC2086 # two arguments
  rotate $args
  assert_equals "1 Option --interval needs a number of seconds" "$RC $OUT" "$args"
done

test_start "gnome_gets_both_pictures_of_a_pair"
setup sea-light.jpg sea-dark.jpg
stub gsettings ':'
rotate --once --light
assert_equals 0 "$RC" "exit status"
assert_equals "Wallpaper applied (light): sea-light.jpg" "$OUT" "the picture is named"
assert_equals "$BG picture-uri file://$WALLS/sea-light.jpg
$BG picture-uri-dark file://$WALLS/sea-dark.jpg
gsettings set org.gnome.desktop.screensaver picture-uri file://$WALLS/sea-light.jpg
$BG picture-options zoom" "$(cat "$CALLS")" "light, dark and lock screen"

test_start "the_lock_screen_of_a_pair_follows_the_mode"
: >"$CALLS"
rotate --once --dark
assert_equals "gsettings set org.gnome.desktop.screensaver picture-uri file://$WALLS/sea-dark.jpg" \
  "$(grep screensaver "$CALLS")" "a dark desktop has a dark lock screen"
assert_contains "$BG picture-uri file://$WALLS/sea-light.jpg" "$(cat "$CALLS")" "the light picture stays the light one"

test_start "gnome_gets_a_single_picture_for_everything"
setup sea-dark.jpg
stub gsettings ':'
rotate --once --dark --unknown-option
assert_equals 0 "$RC" "an option it does not know is ignored"
assert_equals "$BG picture-uri file://$WALLS/sea-dark.jpg
$BG picture-uri-dark file://$WALLS/sea-dark.jpg
gsettings set org.gnome.desktop.screensaver picture-uri file://$WALLS/sea-dark.jpg
$BG picture-options zoom" "$(cat "$CALLS")" "a -dark picture without its -light one"

test_start "the_mode_follows_the_desktop"
setup sea-light.jpg sea-dark.jpg
# shellcheck disable=SC2016 # the stub's own argument
stub gsettings '[[ $1 != get ]] || echo "'"'prefer-dark'"'"'
rotate --once
assert_contains "applied (dark): sea-dark.jpg" "$OUT" "a dark desktop"
# shellcheck disable=SC2016
stub gsettings '[[ $1 != get ]] || echo "'"'default'"'"'
rotate --once
assert_contains "applied (light): sea-light.jpg" "$OUT" "any other"

test_start "without_gsettings_the_other_setters_are_used_in_dark_mode"
setup sea-light.jpg sea-dark.jpg
stub feh ':'
rotate --once
assert_equals 0 "$RC" "feh: exit status"
assert_equals "feh --bg-fill $WALLS/sea-dark.jpg" "$(cat "$CALLS")" "feh"
stub swaybg ':'
stub pkill 'exit 1'
: >"$CALLS"
rotate --once
assert_equals 0 "$RC" "swaybg: exit status, with none running before"
assert_equals "pkill swaybg
swaybg -i $WALLS/sea-dark.jpg -m fill" "$(sort "$CALLS")" "swaybg replaces the running one, and wins over feh"

test_start "a_host_without_a_setter_is_an_error"
setup sea-dark.jpg
rotate --once
assert_equals 1 "$RC" "exit status"
assert_contains "No supported wallpaper setter found (gsettings/swaybg/feh)." "$OUT" "the setters are named"

test_start "another_system_is_an_error"
stub uname 'echo FreeBSD'
rotate --once
assert_equals 1 "$RC" "exit status"
assert_contains "not supported on this OS" "$OUT" "it says why"

test_start "it_rotates_at_the_interval_and_never_repeats_the_last_picture"
setup a-dark.jpg b-dark.jpg
stub feh ':'
# The third wait ends the run.
stub sleep "[[ \$(grep -c '^sleep' '$CALLS') -lt 3 ]]"
stub shuf 'head -1'
LIMIT=10 rotate --interval 42 --dark
assert_equals "3" "$(grep -c '^sleep 42$' "$CALLS")" "it waits the interval between pictures"
shown="$(sed -n 's/^feh.*walls.//p' "$CALLS")"
assert_equals "$(printf '%s\n' "$shown" | uniq)" "$shown" "two in a row are never the same"
assert_equals "3 2" "$(printf '%s\n' "$shown" | wc -l | tr -d ' ') $(printf '%s\n' "$shown" | sort -u | wc -l | tr -d ' ')" \
  "three pictures shown, from the two there are"

test_start "a_single_picture_for_the_mode_keeps_the_rotation_running"
setup only-dark.jpg sea-light.jpg
stub feh ":"
stub sleep "[[ \$(grep -c '^sleep' '$CALLS') -lt 3 ]]"
LIMIT=10 rotate --interval 1 --dark
assert_not_contains "No dark wallpapers found" "$OUT" "the picture on show is not a missing one"
assert_equals "3" "$(grep -c "^feh --bg-fill $WALLS/only-dark.jpg$" "$CALLS")" "it is shown again each round"

test_start "a_picture_of_the_other_mode_is_no_replacement"
setup only-dark.jpg
# The desktop is dark at first, light after the first wait.
stub gsettings "[[ \$1 != get ]] || { grep -q '^sleep' '$CALLS' && echo light || echo dark; }"
stub sleep "[[ \$(grep -c '^sleep' '$CALLS') -lt 3 ]]"
LIMIT=10 rotate --interval 1
assert_equals "1 No light wallpapers found in $WALLS" "$RC $(printf "%s\n" "$OUT" | tail -1)" "the run ends, naming the mode"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
