#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# cd_with_history and proj, run in bash and zsh from both files that define
# cd_with_history: bookmarks, refusals, the recent list and the listing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CD_ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases/cd"
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
mkdir -p "$SANDBOX"/{a,b,c,many,proj/sub}
: >"$SANDBOX/a/file"
: >"$SANDBOX/proj/Makefile"
touch "$SANDBOX"/many/{1,2,3}

# in_cd <shell> <core|all> <code>: run code in a fresh HOME, in the sandbox,
# with the cd functions loaded.
in_cd() {
  local home
  home="$(mktemp -d "$SANDBOX/home.XXXXXX")"
  echo "mark:$SANDBOX/b" >"$home/.dir_bookmarks"
  # shellcheck disable=SC2016
  env -i HOME="$home" PATH=/usr/bin:/bin "$(command -v "$1")" -c '
    if [ "$2" = core ]; then
      . "$1/cd-config.aliases.sh"
      . "$1/cd-utils.aliases.sh"
      . "$1/cd-core.aliases.sh"
    else
      . "$1/cd.aliases.sh"
    fi
    AUTO_LIST_AFTER_CD=false
    cd "$3"
    eval "$4"' _ "$CD_ALIASES" "$2" "$SANDBOX" "$3" 2>&1
}

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); fi

for sh in "${shells[@]}"; do
  for set in core all; do
    test_start "cd_${sh}_${set}_bookmark"
    assert_equals "$SANDBOX/b" "$(in_cd "$sh" "$set" 'cd_with_history mark; echo "$PWD"')" \
      "a bookmark name goes to its directory"

    test_start "cd_${sh}_${set}_refuses"
    assert_equals "Error: Directory 'nowhere' not found
1 $SANDBOX" "$(in_cd "$sh" "$set" 'cd_with_history nowhere; echo "$? $PWD"')" \
      "a missing directory is refused and the shell stays put"

    test_start "cd_${sh}_${set}_recent"
    assert_equals "$SANDBOX/b $SANDBOX/a
$SANDBOX/c" "$(in_cd "$sh" "$set" 'MAX_RECENT_DIRS=2
      for d in a ../b ../a ../c; do cd_with_history "$d"; done
      cd_with_history "$PWD"
      echo "${RECENT_DIRS[*]}"
      cat "$LAST_DIR_FILE"')" \
      "the directories left are kept once, newest first, up to the limit"

    test_start "cd_${sh}_${set}_lists"
    assert_contains "file" "$(in_cd "$sh" "$set" 'AUTO_LIST_AFTER_CD=true; cd_with_history a')" \
      "the directory is listed"

    test_start "cd_${sh}_${set}_large"
    assert_contains "Directory contains 3 items. Skipping automatic listing." \
      "$(in_cd "$sh" "$set" 'AUTO_LIST_AFTER_CD=true; LARGE_DIR_THRESHOLD=3; cd_with_history many')" \
      "a large directory is not listed"
  done
done

# The recent list used to be walked with the caller's own `dir`.
test_start "proj_names_the_root_it_found"
assert_equals "Found project root: $SANDBOX/proj (marker: Makefile)" \
  "$(in_cd bash all 'cd_with_history a; cd_with_history ../proj/sub; proj')" \
  "proj reports the project root, not a recent directory"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
