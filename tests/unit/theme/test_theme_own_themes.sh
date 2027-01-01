#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The user's own themes stand beside the shipped ones, and outlive a release.
#
# `dot theme rebuild` wrote them over the catalogue of the release. Without a
# wallpaper that left 2 of 296 themes, and with a mise install the next
# upgrade brought a new release folder and took the user's themes away.
#
# The whole way a user goes: a release, `dot theme rebuild`, the list, the
# rendered configuration, then the next release.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

if ! command -v python3 >/dev/null 2>&1 || ((BASH_VERSINFO[0] < 4)); then
  echo "SKIP: needs python3 and bash 4"
  echo "RESULTS:0:0:0"
  exit 0
fi

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-own-themes.XXXXXX")" && pwd)"
trap 'rm -rf "${W:?}"' EXIT
H="$W/home"
walls="$H/Pictures/Wallpapers"
mkdir -p "$walls" "$W/tools"
printf '#!/bin/sh\necho a\n' >"$W/tools/magick"
chmod +x "${W:?}/tools/magick"

# release <version>: a mise install of dot that ships three theme pairs.
release() {
  R="$W/installs/github-sebastienrousseau-dotfiles/$1"
  shipped_file="$R/defaults/.theme-manifest/themes.toml"
  mkdir -p "$R/defaults/.theme-manifest" "$R/plugins/theme" "$R/lib"
  trace_copy "$REPO_ROOT/plugins/theme/libexec" "$R/plugins/theme/libexec"
  trace_copy "$REPO_ROOT/lib/dot" "$R/lib/dot"
  local copied
  for copied in plugins/theme/libexec/sync/catalog.sh plugins/theme/libexec/{switch,rebuild-themes}.sh plugins/theme/libexec/switch/picker.sh plugins/theme/libexec/rebuild/discover.sh; do
    trace_as "$R/$copied" "$REPO_ROOT/$copied"
  done
  echo defaults >"$R/.chezmoiroot"
  printf 'theme = "alps-dark"\n' >"$R/defaults/.chezmoidata.toml"
  local name
  for name in alps lake fallback; do
    printf '[themes.%s-dark]\nmode = "dark"\nversion = "%s"\n[themes.%s-dark.term]\nbg = "#000000"\n' "$name" "$1" "$name"
    printf '[themes.%s-light]\nmode = "light"\nversion = "%s"\n[themes.%s-light.term]\nbg = "#ffffff"\n' "$name" "$1" "$name"
  done >"$shipped_file"
  # Releases carry the date of their files, which can be older than a cache.
  touch -t 202001010000 "$shipped_file"
  cat >"$R/plugins/theme/libexec/extract-theme.py" <<'PY'
import sys
name, source = (sys.argv[sys.argv.index(o) + 1] for o in ("--name", "--source"))
if name.startswith("bad"):
    sys.exit(1)
print(f'[themes.{name}]\nversion = "own"\nsource = "{source}"\n[themes.{name}.term]\nbg = "#123456"')
PY
}

# theme <args>: `dot theme` of the release in $R; sets OUT and RC.
theme() {
  OUT="$(cd "$H" && env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$W/tools:$PATH" TERM=dumb LANG=C.UTF-8 NO_COLOR=1 DOTFILES_NONINTERACTIVE=1 \
    bash "$R/plugins/theme/libexec/switch.sh" "$@" </dev/null 2>&1)"
  RC=$?
}
own="$H/.local/share/dotfiles/themes.toml"
# listed: "<family>=<where from>" for each family that `dot theme list` shows.
listed() {
  theme list
  printf '%s\n' "$OUT" | sed 's/ (current)//' | awk '
    $NF == "Shipped" || $NF == "Custom" || $NF == "System" { printf "%s%s=%s", s, $(NF - 1), $NF; s = " " }'
}
sum() { cksum <"$shipped_file"; }
# catalog: the file that the scripts read, for the release in $R.
catalog() {
  env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$PATH" bash -c 'source "$1/plugins/theme/libexec/sync/catalog.sh"; dot_theme_catalog "$2"' _ "$R" "$shipped_file" 2>&1
}

release 1.0.0
shipped="$(sum)"

test_start "a_rebuild_without_wallpapers_changes_nothing"
theme rebuild
assert_equals "1" "$RC" "it is not a success"
assert_contains "No images in $walls" "$OUT" "it says which folder is empty"
assert_contains "Nothing was changed" "$OUT" "and that the themes are safe"
assert_equals "$shipped alps=Shipped lake=Shipped" "$(sum) $(listed)" "every shipped theme is still there"
assert_file_not_exists "$own" "no file of own themes appears"

test_start "an_unknown_option_is_refused_before_anything_is_made"
printf img >"$walls/Lake.png"
printf img >"$walls/Reef.png"
theme rebuild --dryrun
assert_equals "64" "$RC" "a usage error"
assert_contains "unknown option: --dryrun" "$OUT" "the option is named"
assert_file_not_exists "$own" "nothing is written"

test_start "a_dry_run_says_what_it_would_do"
theme rebuild --dry-run
assert_equals "0" "$RC" "it succeeds"
assert_contains "Would make 4 themes" "$OUT" "it counts them"
assert_file_not_exists "$own" "nothing is written"

test_start "help_does_not_rebuild"
theme rebuild --help
assert_equals "0" "$RC" "it succeeds"
assert_contains "Usage: dot theme rebuild" "$OUT" "the usage"
assert_file_not_exists "$own" "nothing is written"

test_start "own_themes_stand_beside_the_shipped_ones"
theme rebuild
assert_equals "0" "$RC" "the rebuild succeeds"
assert_equals "$shipped" "$(sum)" "the release is not changed"
assert_equals "alps=Shipped lake=Custom reef=Custom" "$(listed)" "one list, and where each comes from"

test_start "own_themes_survive_the_next_release"
rm -f "${walls:?}/Reef.png"
release 1.1.0
assert_equals "alps=Shipped lake=Custom reef=Custom" "$(listed)" "nothing of the user's is gone, even without its image"
all="$(catalog)"
assert_equals "1.1.0 own" "$(awk -F'"' '
  /^\[themes.alps-dark\]/ { which = "a" }
  /^\[themes.lake-dark\]/ { which = "b" }
  /^version/ { seen[which] = $2; which = "" }
  END { print seen["a"], seen["b"] }' "$all")" "shipped themes are the new release's; an own theme wins over its namesake"
assert_equals "1" "$(grep -c '^\[themes.lake-dark\]' "$all")" "each theme is there once"

test_start "a_change_in_the_same_second_is_seen"
# bash 3.2 (macOS) compares file times in whole seconds.
cp "$own" "$W/own.before"
printf '[themes.late-dark]\nmode = "dark"\n' >>"$own"
touch -r "$all" "$own"
assert_equals "1" "$(grep -c '^\[themes.late-dark\]' "$(catalog)")" "the new theme is in the list at once"
cp "$W/own.before" "$own"

test_start "images_that_give_no_theme_change_nothing"
before="$(cksum <"$own")"
mv "${walls:?}/Lake.png" "${walls:?}/bad.png"
theme rebuild
assert_equals "1" "$RC" "it is not a success"
assert_contains "No theme could be made" "$OUT" "it says so"
assert_equals "$before" "$(cksum <"$own")" "the user's themes are as they were"

test_start "a_cache_that_cannot_be_written_is_said"
rm -rf "${H:?}/.cache"
printf 'a file, not a folder\n' >"$H/.cache"
got="$(catalog)"
assert_contains "your own themes are left out" "$got" "a warning, not silence"
assert_contains "$shipped_file" "$got" "the shipped themes still work"
rm -f "${H:?}/.cache"

if command -v chezmoi >/dev/null 2>&1; then
  test_start "the_rendered_configuration_uses_the_own_theme"
  S="$W/src"
  mkdir -p "$S/.theme-manifest" "$S/.chezmoitemplates" "$W/data/dotfiles"
  trace_copy "$REPO_ROOT/defaults/.chezmoitemplates/theme-subset" "$S/.chezmoitemplates/"
  cp "$shipped_file" "$S/.theme-manifest/"
  : >"$W/render.toml"
  # bg <theme> [NAME=value]: the background that a template gets for it, and
  # how many themes it had to read.
  bg() {
    env -i HOME="$H" PATH="$PATH" "${2:-A=b}" chezmoi --config "$W/render.toml" --source "$S" --destination "$H" \
      --persistent-state "$W/state.boltdb" execute-template \
      "{{ \$t := (includeTemplate \"theme-subset\" (dict \"theme\" \"$1\") | fromToml).themes }}{{ (index \$t \"$1\").term.bg }} {{ len \$t }}" 2>&1
  }
  assert_equals "#123456 2" "$(bg reef-dark)" "a theme only the user has"
  assert_equals "#123456 2" "$(bg lake-dark)" "the user's version of a shipped one"
  assert_equals "#000000 2" "$(bg alps-dark)" "a shipped one"
  mv "${own:?}" "$W/data/dotfiles/themes.toml"
  assert_equals "#000000 2" "$(bg lake-dark)" "without own themes, the shipped one"
  assert_equals "#123456 2" "$(bg lake-dark XDG_DATA_HOME="$W/data")" "XDG_DATA_HOME is followed"
fi

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
