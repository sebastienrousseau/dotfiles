#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# `dot cli install <part>` for a part that is not here: it is fetched from the
# release of its own repository, as the one file that lib/dot/parts.sha256
# names, and is there whole or not at all.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/missing-part.XXXXXX")" && pwd -P)"
trap 'chmod -R u+w "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1 DOTFILES_NONINTERACTIVE=1
unset XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME XDG_DATA_HOME
D="$WORK/dot"
mkdir -p "$HOME" "$WORK/bin" "$D/plugins"
trace_copy "$REPO_ROOT/bin" "$D/bin"
trace_copy "$REPO_ROOT/lib" "$D/lib"
trace_copy "$REPO_ROOT/plugins/cli" "$D/plugins/cli"
for part in "$REPO_ROOT"/plugins/*/; do
  part="${part%/}"
  case "${part##*/}" in cli | fleet) ;; *) ln -s "$part" "$D/plugins/" ;; esac
done

URL="https://github.com/sebastienrousseau/dot-fleet/releases/download/v1.2.3/dot-fleet-1.2.3.tar.gz"
printf '#!/usr/bin/env bash\necho "$*" >>"$WORK/calls"\n[[ -f "$WORK/archive" ]] || exit 22\nwhile [[ $# -gt 0 ]]; do\n  [[ "$1" != -o ]] || cp "$WORK/archive" "$2"\n  shift\ndone\n' >"$WORK/bin/curl"
chmod +x "${WORK:?}/bin/curl"
export WORK PATH="$WORK/bin:$PATH"

# offer FOLDER: its files are the archive, and the list names it.
offer() {
  tar -czf "$WORK/archive" -C "$1" .
  sum="$({ sha256sum "$WORK/archive" 2>/dev/null || shasum -a 256 "$WORK/archive"; } | cut -d' ' -f1)"
  printf '# the parts\n%s  %s\n' "$sum" "$URL" >"$D/lib/dot/parts.sha256"
}
run() {
  RC=0
  OUT="$(bash "$D/bin/dot" "$@" </dev/null 2>&1)" || RC=$?
}
# nothing_left: neither the part nor a piece of it.
nothing_left() { assert_equals "" "$(find "$D/plugins" -mindepth 1 -maxdepth 1 \( -name fleet -o -name '.fetch*' \))" "$1"; }

test_start "a_part_that_no_list_names_is_not_looked_for"
run fleet status
assert_equals "127" "$RC" "it is not here"
assert_contains "'dot cli install fleet --yes' installs it" "$OUT" "and dot says how to get it"
run cli install fleet --yes
assert_equals "1" "$RC" "this version has no file for it"
assert_contains "names no file for it" "$OUT" "and says so"
assert_file_not_exists "$WORK/calls" "nothing is downloaded"

test_start "installing_is_a_preview_first"
offer "$REPO_ROOT/plugins/fleet"
run cli install fleet
assert_equals "0" "$RC" "it ends well"
assert_contains "$URL" "$OUT" "and says what would come from where"
assert_file_not_exists "$WORK/calls" "nothing is downloaded"
nothing_left "nor written"

test_start "another_file_than_the_named_one_is_refused"
printf 'x' >>"$WORK/archive"
run cli install fleet --yes
assert_equals "1" "$RC" "it ends with an error"
assert_contains "checksum mismatch: dot-fleet-1.2.3.tar.gz" "$OUT" "that names the file"
nothing_left "nothing of it stays"
rm "$WORK/archive"
run cli install fleet --yes
assert_equals "1" "$RC" "nor without a network"
assert_contains "could not be downloaded; nothing changed" "$OUT" "it says that nothing changed"
nothing_left "and nothing did"

test_start "an_archive_that_is_not_this_part_is_refused"
mkdir "$WORK/other"
offer "$REPO_ROOT/plugins/top"
run cli install fleet --yes
assert_contains "does not hold this part" "$OUT" "another part"
cp -R "$REPO_ROOT/plugins/fleet/." "$WORK/other"
printf '[plugin]\nname = "fleets"\n' >"$WORK/other/dot-plugin.toml"
offer "$WORK/other"
run cli install fleet --yes
assert_contains "does not hold this part" "$OUT" "one that calls itself something else"
cp "$REPO_ROOT/plugins/fleet/dot-plugin.toml" "$WORK/other"
ln -s /etc "$WORK/other/etc"
offer "$WORK/other"
run cli install fleet --yes
assert_equals "1" "$RC" "one with a link out of it"
nothing_left "neither is there"

test_start "without_a_place_to_work_in_it_fails"
rc=0
(
  SDK="$D/lib/dot" SCRIPT_DIR="$D/plugins/cli/libexec" PARTS_HOME="$WORK/no-such-folder"
  source "$D/plugins/cli/libexec/part-fetch.sh"
  part_fetch fleet "$sum  $URL"
) 2>/dev/null || rc=$?
assert_equals "1" "$rc" "it does not say that it is done"

test_start "what_is_in_its_place_is_not_written_over"
offer "$REPO_ROOT/plugins/fleet"
mkdir "$D/plugins/fleet"
touch "$D/plugins/fleet/mine"
run cli install fleet --yes
assert_contains "is there and is not that part" "$OUT" "it says what is in the way"
assert_equals "1 mine" "$RC $(ls "$D/plugins/fleet")" "which stays"
rm -r "${D:?}/plugins/fleet"
if [[ "$(id -u)" != 0 ]]; then
  chmod a-w "$D/plugins"
  run cli install fleet --yes
  chmod u+w "$D/plugins"
  assert_contains "install the package dot-fleet of your system" "$OUT" "a dot of the system is left alone"
fi

test_start "the_named_file_is_installed_and_runs"
mkdir "$WORK/given"
tar -xzf "$WORK/archive" -C "$WORK/given"
mkdir -p "$HOME/.config/dot"
printf 'fleet\n' >"$HOME/.config/dot/parts-off"
run cli install fleet --yes
assert_equals "0" "$RC" "$OUT"
assert_equals "" "$(diff -r "$WORK/given" "$D/plugins/fleet")" "it is the same, file for file"
assert_file_not_exists "$HOME/.config/dot/parts-off" "and on, also when it was switched off before"
run fleet --version
assert_contains "dot-fleet " "$OUT" "its command answers"
run help fleet
assert_equals "0" "$RC" "and so does its help"
run cli install fleet --yes
assert_contains "comes with dot, and is on" "$OUT" "a second time there is nothing to do"

test_start "a_word_that_is_no_part_goes_to_the_registry"
run cli install flet
assert_not_contains "part of dot" "$OUT" "as before"

print_summary
