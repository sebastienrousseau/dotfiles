#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # the code in quotes is for the shells under test
# cd-bookmarks.aliases.sh, in bash and in zsh. A bookmark of the cd aliases is
# found from anywhere and by its whole name only, and Tab offers the names that
# the command knows. The bm script has its own test: test_bm_actions.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/cd-bookmarks.XXXXXX")" && pwd -P)"
trap 'chmod -R u+rwx "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK"/{here/sub,'a & b|c:d',locked,gone} "$WORK/home/.config/shell"

# in_cd CODE [NAME=VALUE...]: CODE in $SH and $WORK/here, after the cd aliases.
in_cd() {
  local code="$1"
  shift
  (cd "$WORK/here" && env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$PATH" TERM=dumb AUTO_LIST_AFTER_CD=false "$@" "$SH" -c '
    code="$1"; shift
    for file in "$@"; do . "$file"; done
    eval "$code"' _ "$code" "$REPO_ROOT"/defaults/.chezmoitemplates/aliases/cd/*.aliases.sh 2>&1)
}
# saved: the bookmark file; there is none at first.
saved() { cat "$WORK/home/.dir_bookmarks" 2>/dev/null; }

add_and_go() {
  test_start "${NAME}_a_bookmark_is_found_from_anywhere"
  assert_equals $'No bookmarks found.\nUsage: bookmark <bookmark_name> [directory]\nNo bookmarks found.' \
    "$(in_cd 'bookmark_list; bookmark')" "none at first"
  assert_equals "Bookmark 'rel' created for directory '$WORK/here/sub'" "$(in_cd 'bookmark rel sub')" "a folder named from here"
  assert_equals "$WORK/here/sub" "$(in_cd 'cd /; goto rel; pwd')" "is reached from somewhere else"
  assert_equals "Bookmark 'odd' created for directory '$WORK/a & b|c:d'" "$(in_cd 'bookmark odd "../a & b|c:d"')" "any letter in it"
  assert_equals "$WORK/a & b|c:d" "$(in_cd 'goto odd; pwd')" "is kept"
  assert_equals "$WORK/a & b|c:d" "$(in_cd 'cd_with_history odd; pwd')" "for cd too"
  in_cd 'bookmark here' >/dev/null
  assert_equals "rel:$WORK/here/sub
odd:$WORK/a & b|c:d
here:$WORK/here" "$(saved)" "without a folder it is this one"
  assert_contains "rel" "$(in_cd bookmark_list)" "bookmark_list shows them"
  assert_contains "$WORK/here/sub" "$(in_cd bookmark)" "and so does bookmark alone"
}

update_and_remove() {
  test_start "${NAME}_update_and_remove_change_one_line"
  assert_equals "Bookmark 'rel' updated to '$WORK/a & b|c:d'" "$(in_cd 'bookmark_update rel "$HOME/../a & b|c:d/."' | sed 's|home/../||; s|/\.||')" "to another folder"
  assert_equals "Bookmark 'odd' updated to '$WORK/here'" "$(in_cd 'bookmark_update odd')" "or this one"
  assert_equals "rel:$WORK/a & b|c:d
odd:$WORK/here
here:$WORK/here" "$(saved)" "each in its place"
  assert_equals "Bookmark 'odd' removed" "$(in_cd 'bookmark_remove odd')" "removed"
  assert_equals "rel:$WORK/a & b|c:d
here:$WORK/here" "$(saved)" "and the others stay"
}

# `cd ..` looked the name up as a pattern: with a bookmark of two letters it
# went there and not to the parent.
whole_names() {
  test_start "${NAME}_a_name_is_not_a_pattern"
  in_cd 'bookmark ab ../locked; bookmark x ../locked' >/dev/null
  assert_equals "$WORK" "$(in_cd 'cd_with_history ..; pwd')" "two dots are the parent"
  assert_equals "$WORK/here" "$(in_cd 'cd_with_history .; pwd')" "one is this folder"
  assert_equals "Bookmark 'a.' not found." "$(in_cd 'goto a.')" "for goto"
  assert_equals "Bookmark '.*' does not exist." "$(in_cd 'bookmark_remove ".*"')" "for bookmark_remove"
  assert_equals 4 "$(saved | grep -c .)" "which leaves them all"
}

refusals() {
  local code want
  test_start "${NAME}_what_cannot_be_done_is_said"
  mkdir -p "$WORK/gone" && in_cd 'bookmark gone ../gone; bookmark locked ../locked' >/dev/null && rmdir "$WORK/gone"
  while IFS='|' read -r code want; do
    assert_equals "$want
1" "$(in_cd "$code"'; echo $?')" "$code"
  done <<'EOF'
bookmark "a b"|Error: Bookmark name can only contain letters, numbers, underscores and hyphens
bookmark new nowhere|Error: Cannot bookmark non-existent directory 'nowhere'
bookmark here|Bookmark 'here' already exists. Use 'bookmark_update' to update it.
bookmark_update|Usage: bookmark_update <bookmark_name> [directory]
bookmark_update "a b"|Error: Bookmark name can only contain letters, numbers, underscores and hyphens
bookmark_update here nowhere|Error: Cannot bookmark non-existent directory 'nowhere'
bookmark_update other|Bookmark 'other' does not exist. Use 'bookmark' to create it.
bookmark_remove|Usage: bookmark_remove <bookmark_name>
bookmark_remove other|Bookmark 'other' does not exist.
goto other|Bookmark 'other' not found.
BOOKMARK_FILE=/none; goto here|No bookmarks found.
BOOKMARK_FILE=/none/x; bookmark new|Error: Could not create bookmark file
safe_write_file() { return 1; }; bookmark new|Error: Failed to write bookmark
EOF
  assert_contains "Usage: goto <bookmark_name>" "$(in_cd goto)" "goto alone"
  assert_contains "no longer exists" "$(in_cd 'goto gone')" "goto a folder that went away"
  assert_equals $'No bookmarks found.\nBookmark \'here\' does not exist.' "$(in_cd 'BOOKMARK_FILE=/none; bookmark_remove here')" "no file"
  for code in '_bookmark_path() { return 1; }; bookmark new' '_bookmark_path() { return 1; }; bookmark_update here' \
    '_bookmark_drop() { return 1; }; bookmark_update here' '_bookmark_drop() { return 1; }; bookmark_remove here'; do
    assert_equals 1 "$(in_cd "$code"'; echo $?')" "$code"
  done
  # Root may enter any folder.
  [[ "$(id -u)" != 0 ]] || return 0
  chmod 000 "$WORK/locked"
  assert_equals "Error: Cannot bookmark inaccessible directory '../locked'" "$(in_cd 'bookmark new ../locked')" "a folder that is locked"
  assert_contains "is inaccessible" "$(in_cd 'goto locked')" "or was locked since"
  chmod 755 "$WORK/locked"
}

last_and_recent() {
  test_start "${NAME}_the_last_folder_and_the_recent_ones"
  assert_equals "$WORK/here/sub" "$(in_cd 'cd_with_history sub; cd /; lwd; pwd')" "lwd goes back"
  assert_equals $'No last working directory saved.\n1' "$(in_cd 'LAST_DIR_FILE=/none; lwd; echo $?')" "when there is one"
  assert_equals $'Last working directory no longer exists or is inaccessible.\n1' \
    "$(in_cd 'echo /none >"$LAST_DIR_FILE"; lwd; echo $?')" "that is still there"
  assert_contains "$WORK/here (current)" "$(in_cd 'cd_with_history sub; cd_with_history ..; echo | dirhistory')" "dirhistory marks this one"
  assert_equals "0:Darwin:-G: 0:Other::" "$(in_cd 'OSTYPE=darwin24; . "$3"; printf "$?:$DOTFILES_OS:$LS_COLOR_OPT:$LS_GROUP_DIRS "
    uname() { echo Other; }; OSTYPE=other; . "$3"; printf "$?:$DOTFILES_OS:$LS_COLOR_OPT:$LS_GROUP_DIRS"' | sed 's/:$/:/')" "ls gets the options of the system"
}

cd_messages() {
  test_start "${NAME}_the_small_cd_commands"
  assert_equals $'No project root found.\n1' "$(in_cd 'markers=(); cd /; proj; echo $?' | tail -n 2)" "proj without a project"
  assert_contains "OS detected: " "$(in_cd cd_aliases_version)" "the version names the system"
  assert_equals "Error: Could not create directory $WORK/home/.dir_bookmarks/x
1" "$(in_cd 'safe_write_file "$HOME/.dir_bookmarks/x/y" text; echo $?')" "a file that has no place"
}

completion() {
  local code
  test_start "${NAME}_tab_offers_the_names_the_command_knows"
  printf 'proj /tmp\nplay /var\n' >"$WORK/home/.config/shell/bookmarks"
  if [[ "$NAME" == bash ]]; then
    code='tab() { COMP_WORDS=("$1" "$2") COMP_CWORD="${3:-1}" COMPREPLY=(); _bookmark_complete "$1"; echo "$1: ${COMPREPLY[*]}"; }
      complete -p goto bmg | sed "s/ [a-z]*$//" | sort -u; tab goto h; tab bookmark_remove ""; tab bmg pl; tab bmu ""; tab bmg pl 2'
    assert_equals "complete -F _bookmark_complete
goto: here
bookmark_remove: rel here ab x gone locked
bmg: play
bmu: proj play
bmg: " "$(in_cd "$code")" "bookmarks for goto, those of bm for bmg"
    # bash 3.2 has no mapfile.
    assert_equals "bmg: play" "$(in_cd "enable -n mapfile 2>/dev/null; ${code%%complete -p*} tab bmg pl")" "without mapfile"
  else
    code='compadd() { shift 2; echo "$words[1]: $*"; }; words=(goto ""); _bookmark_complete_zsh
      words=(bmg ""); _bookmark_complete_zsh; BOOKMARK_FILE=/none; words=(goto ""); _bookmark_complete_zsh'
    in_cd 'print -l $functions[_bookmark_complete_zsh]' >"$WORK/early"
    assert_equals "" "$(cat "$WORK/early")" "nothing before zsh can complete"
    assert_equals "goto bookmark_update bookmark_remove bmg bmu bmr
goto: rel here ab x gone locked
bmg: proj play
goto: " "$(in_cd "compdef() { printf \"%s \" \$2 | tee -a \$HOME/defs >/dev/null; }; . \"\$2\"; sed 's/ \$//' \$HOME/defs; echo; $code")" "bookmarks for goto, those of bm for bmg"
  fi
}

shells=("$BASH")
! zsh="$(type -P zsh)" || shells+=("$zsh")
for SH in "${shells[@]}"; do
  NAME="${SH##*/}"
  rm -f "$WORK/home/.dir_bookmarks"
  add_and_go
  update_and_remove
  whole_names
  refusals
  last_and_recent
  cd_messages
  completion
done

print_summary
