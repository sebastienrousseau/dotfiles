#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# cd_with_history, mkcd, proj, the parent shortcuts and RESTORE_LAST_DIR, run
# in bash and zsh with all of cd-*.aliases.sh loaded, as a shell loads them:
# cd/cd-config.aliases.sh cd/cd-core.aliases.sh cd/cd-init.aliases.sh
# cd/cd-navigation.aliases.sh cd/cd-shortcuts.aliases.sh cd/cd-utils.aliases.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

CD_ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases/cd"
SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
mkdir -p "$SANDBOX"/{a,b,c,many,proj/sub}
: >"$SANDBOX/a/file"
: >"$SANDBOX/proj/Makefile"
touch "$SANDBOX"/many/{1,2,3}

# in_cd <shell> <code> [VAR=value]...: run code in a fresh HOME, in the
# sandbox, with the cd functions loaded and the variables set before that. An
# `ls` that shows its options stands in for the real one.
printf '#!/bin/sh\n[ -t 1 ] || case "$1" in -lh) echo "ls $*" ;; *) exec /bin/ls "$@" ;; esac\n' >"$SANDBOX/ls"
chmod +x "$SANDBOX/ls"
cp "$REPO_ROOT/defaults/dot_local/bin/executable_bm" "$SANDBOX/bm"
chmod +x "$SANDBOX/bm"
in_cd() {
  local home sh="$1" code="$2"
  shift 2
  home="$(mktemp -d "$SANDBOX/home.XXXXXX")"
  echo "mark:$SANDBOX/b" >"$home/.dir_bookmarks"
  echo "$SANDBOX/c" >"$home/.last_working_dir"
  # shellcheck disable=SC2016
  env -i "${TRACE_ENV[@]}" HOME="$home" PATH="$SANDBOX:/usr/bin:/bin" AUTO_LIST_AFTER_CD=false "$@" "$(command -v "$sh")" -c '
    [ -n "${ZSH_VERSION:-}" ] || shopt -s expand_aliases
    cd "$2"
    for f in "$1"/cd-*.aliases.sh; do . "$f"; done
    eval "$3"' _ "$CD_ALIASES" "$SANDBOX" "$code" 2>&1
}

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); fi

for sh in "${shells[@]}"; do
  test_start "cd_${sh}_bookmark"
  assert_equals "$SANDBOX/b" "$(in_cd "$sh" 'cd_with_history mark; echo "$PWD"')" \
    "a bookmark name goes to its directory"
  assert_equals "$SANDBOX/a" "$(in_cd "$sh" 'rm ~/.dir_bookmarks; cd_with_history a; echo "$PWD"')" \
    "no bookmarks file is no error"

  test_start "cd_${sh}_refuses"
  assert_equals "Error: Directory 'nowhere' not found
1 $SANDBOX" "$(in_cd "$sh" 'cd_with_history nowhere; echo "$? $PWD"')" \
    "a missing directory is refused and the shell stays put"
  if [[ "$EUID" -ne 0 ]]; then
    assert_equals "Error: Directory 'shut' is not readable
1
Error: Directory 'shut' is not accessible
1 $SANDBOX" "$(in_cd "$sh" 'mkdir -p shut; chmod 300 shut; cd_with_history shut; echo $?
      chmod 600 shut; cd_with_history shut; echo "$? $PWD"; chmod 700 shut')" \
      "so is one without the permissions, with the reason"
  fi

  test_start "cd_${sh}_recent"
  assert_equals "$SANDBOX/b $SANDBOX/a
$SANDBOX/c" "$(in_cd "$sh" 'for d in a ../b ../a ../c; do cd_with_history "$d"; done
    cd_with_history "$PWD"
    echo "${RECENT_DIRS[*]}"
    cat "$LAST_DIR_FILE"' MAX_RECENT_DIRS=2)" \
    "the directories left are kept once, newest first, up to the limit"
  assert_equals "$SANDBOX/a $SANDBOX" "$(in_cd "$sh" 'cd_with_history a; cd_with_history ../b; echo "${RECENT_DIRS[*]}"' MAX_RECENT_DIRS=2)" \
    "as many as the limit all stay"

  test_start "cd_${sh}_lists"
  assert_equals "ls -lh --colour --dirs
ls -lh -a --colour --dirs
ls -lh --dirs
ls -lh --colour
ls -lh" "$(in_cd "$sh" 'LS_COLOR_OPT=--colour LS_GROUP_DIRS=--dirs; cd_with_history a
    SHOW_HIDDEN_FILES=true; cd_with_history .; SHOW_HIDDEN_FILES=false
    ENABLE_COLOR_OUTPUT=false; cd_with_history .; ENABLE_COLOR_OUTPUT=true
    ENABLE_DIR_GROUPING=false; cd_with_history .; ENABLE_DIR_GROUPING=true
    LS_COLOR_OPT= LS_GROUP_DIRS=; cd_with_history .' AUTO_LIST_AFTER_CD=true)" \
    "with the options that are on"

  test_start "cd_${sh}_large"
  assert_equals "Directory contains 3 items. Skipping automatic listing.
Use 'ls' to list contents.
0
ls -lh" "$(in_cd "$sh" 'LS_COLOR_OPT= LS_GROUP_DIRS=
    cd_with_history many; echo $?; LARGE_DIR_THRESHOLD=4; cd_with_history .' AUTO_LIST_AFTER_CD=true LARGE_DIR_THRESHOLD=3)" \
    "a directory at the limit is not listed, one below it is"

  test_start "mkcd_${sh}"
  assert_equals "$SANDBOX/new.$sh/deep" "$(in_cd "$sh" 'mkcd "$PWD/new.'"$sh"'/deep"; echo "$PWD"')" "makes it and goes there"
  assert_equals "Usage: mkcd <directory_name>
1" "$(in_cd "$sh" 'mkcd ""; echo $?')" "wants a name"
  assert_contains "Error: Failed to create directory 'a/file/x'
1 $SANDBOX" "$(in_cd "$sh" 'mkcd a/file/x; echo "$? $PWD"')" "says when it cannot"

  # `up` once stood behind these: a script, which cannot move the shell.
  test_start "parents_${sh}"
  assert_equals "/1/2/3/4 /1/2/3 /1/2 /1 " "$(in_cd "$sh" 'mkdir -p 1/2/3/4/5; top="$PWD"
    for up in .. ... .... .....; do cd "$top/1/2/3/4/5"; eval "$up"; printf "%s " "${PWD#$top}"; done')" "one level a dot"
  assert_equals "$SANDBOX" "$(in_cd "$sh" 'cd 1/2/3/4/5; eval "......"; echo "$PWD"')" "up to five"

  # `bm` is itself an alias for `bm add`: each of the others once added a
  # bookmark called list, update, remove or goto.
  test_start "bookmark_aliases_${sh}"
  assert_equals "Bookmark 'work' added for $SANDBOX/a
work $SANDBOX/a
Bookmark 'work' updated to $SANDBOX/b
0 $SANDBOX/b
1 $SANDBOX/c
Bookmark 'work' removed
end" "$(in_cd "$sh" 'cd a; eval "bm work"; eval "bml"; cd ../b; eval "bmu work"; cd ../c
    bmg work; echo "$? $PWD"; cd ../c; bmg nobody 2>/dev/null; echo "$? $PWD"
    eval "bmr work"; eval "bml"; echo end')" "add, list, update, go, remove"

  # An alias to a directory is there only while the directory is.
  test_start "directory_aliases_${sh}"
  names="app cod dsk doc dotf dotd dwn hom mus pic vid etc var tmp usr"
  defined='for n in '"$names"'; do ! alias "$n" >/dev/null 2>&1 || printf "%s " "$n"; done'
  assert_equals "$names " "$(in_cd "$sh" 'unalias -a
    mkdir -p ~/Applications ~/Code ~/Desktop ~/Documents ~/.dotfiles ~/Downloads ~/Music ~/Pictures ~/Videos
    . "$1/cd-shortcuts.aliases.sh"; '"$defined")" "all of them with every directory there"
  assert_equals "hom etc var tmp usr " "$(in_cd "$sh" "$defined")" "in a bare home only those that lead somewhere"
  assert_equals "" "$(in_cd "$sh" 'unalias -a; APP_DIR=/no CODE_DIR=/no DESK_DIR=/no DOCS_DIR=/no DOTF_DIR=/no
    DOWN_DIR=/no HOME_DIR=/no MUSIC_DIR=/no PICS_DIR=/no VIDS_DIR=/no
    _cd_work_aliases; _cd_media_aliases; '"$defined")" "none without them"

  test_start "restore_last_dir_${sh}"
  assert_equals "$SANDBOX/c 1" "$(in_cd "$sh" 'echo "$PWD ${DOTFILES_INIT_DONE:-}"' RESTORE_LAST_DIR=true)" "a new shell starts in the last directory"
  assert_equals "$SANDBOX " "$(in_cd "$sh" 'echo "$PWD ${DOTFILES_INIT_DONE:-}"')" "only when asked"
  assert_equals "$SANDBOX" "$(in_cd "$sh" 'echo "$PWD"' RESTORE_LAST_DIR=true DOTFILES_INIT_DONE=1)" "and not in a shell inside that one"
done

# The recent list used to be walked with the caller's own `dir`.
test_start "proj_names_the_root_it_found"
assert_equals "Found project root: $SANDBOX/proj (marker: Makefile)" \
  "$(in_cd bash 'cd_with_history a; cd_with_history ../proj/sub; proj')" \
  "proj reports the project root, not a recent directory"

test_start "mcd_makes_a_folder_and_goes_there"
for sh in bash zsh; do
  command -v "$sh" >/dev/null 2>&1 || continue
  assert_equals "$SANDBOX/new/deep" "$(in_cd "$sh" 'mcd new/deep; pwd')" "$sh: made and entered"
  assert_equals "failed $SANDBOX" "$(in_cd "$sh" 'mcd a/file/x 2>/dev/null || echo "failed $PWD"')" "$sh: one that cannot be made is a failure, and you stay"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
