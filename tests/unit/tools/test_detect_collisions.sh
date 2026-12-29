#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# scripts/tools/detect-collisions.py names each alias or function that two
# files define, with both files, and fails; one file may repeat itself.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! python3 -c '' 2>/dev/null; then
  test_start "detect_collisions"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/collisions.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
T="$WORK/src/.chezmoitemplates"
mkdir -p "$T/aliases/git" "$T/functions" "$WORK/old"
# scan [FOLDER]: sets OUT and RC.
scan() {
  RC=0
  OUT="$(DOTFILES_DIR="${1:-$WORK}" python3 "$REPO_ROOT/scripts/tools/detect-collisions.py" 2>&1)" || RC=$?
}

test_start "names_used_once_pass"
echo src >"$WORK/.chezmoiroot"
printf "alias g='git'\nif x; then\n  alias g=\"git -c a=b\"\nfi\n" >"$T/aliases/git/git.aliases.sh"
printf 'serve() {\n  :\n}\nfunction walk {\n  :\n}\n' >"$T/functions/serve.sh"
printf "alias g='not a script'\n" >"$T/aliases/README.md"
scan
assert_equals "0" "$RC" "$OUT"
assert_contains "Scanning for collisions within $T..." "$OUT" "in the folder .chezmoiroot names"
assert_contains "No collisions found" "$OUT" "one file may define a name twice"

test_start "a_name_in_two_files_fails_with_both"
printf "alias walk='x'\n" >"$T/aliases/walk.aliases.sh"
printf 'serve() {\n  :\n}\n' >"$T/functions/other.sh"
scan
assert_equals "1" "$RC" "it fails"
assert_contains "Found 2 collisions/duplicates:" "$OUT" "with the number"
assert_contains "'walk' (function) in functions/serve.sh conflicts with (alias) in aliases/walk.aliases.sh" "$OUT" "an alias and a function"
assert_contains "'serve' (function) in functions/" "$OUT" "and two functions"

test_start "a_tree_without_a_subfolder_is_read_too"
echo gone >"$WORK/old/.chezmoiroot"
cp -R "$T" "$WORK/old/.chezmoitemplates"
rm "${WORK:?}/old/.chezmoitemplates/functions/other.sh" "${WORK:?}/old/.chezmoitemplates/aliases/walk.aliases.sh"
scan "$WORK/old"
assert_equals "0" "$RC" "with a .chezmoiroot that names nothing: $OUT"
scan "$WORK/none"
assert_equals "1|Nothing was scanned: $WORK/none/.chezmoitemplates/aliases does not exist. Is DOTFILES_DIR right?" \
  "$RC|$(tail -n 1 <<<"$OUT")" "and no folder is no clean result"

test_start "a_script_without_a_named_tree_reads_its_own"
mkdir -p "$WORK/src/scripts/tools"
cp "$REPO_ROOT/scripts/tools/detect-collisions.py" "$WORK/src/scripts/tools/"
OUT="$(env -u DOTFILES_DIR python3 "$WORK/src/scripts/tools/detect-collisions.py" 2>&1)"
assert_contains "Scanning for collisions within $T..." "$OUT" "the one it lies in"

print_summary
