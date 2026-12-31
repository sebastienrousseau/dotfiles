#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The screen of dot ai is a part of its own (features.dot_ai): switched off, its
# source is not deployed and what was installed goes, but never the threads.
# `dot ai -c` and `-r` open it at the latest thread and at the list.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-ai-flag.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# rendered FLAG FILE: a template of the repository, for a host with the flag.
rendered() {
  printf '[data.features]\ndot_ai = %s\n' "$1" >"$WORK/chezmoi.toml"
  chezmoi --source "$REPO_ROOT/defaults" --config "$WORK/chezmoi.toml" --destination "$WORK/home" \
    execute-template <"$REPO_ROOT/defaults/$2"
}

ignored() {
  rendered "$1" .chezmoiignore.tmpl 2>/dev/null | grep -qx '\.local/share/dot-ai' && echo yes || echo no
}

if command -v chezmoi >/dev/null 2>&1; then
  test_start "the_source_comes_only_with_the_flag"
  assert_equals "no yes" "$(ignored true) $(ignored false)" "deployed when on, left out when off"

  test_start "the_source_goes_with_the_part"
  mkdir -p "$WORK/me/.config/dot"
  printf 'fleet\nai\n' >"$WORK/me/.config/dot/parts-off"
  assert_equals "yes" "$(HOME="$WORK/me" XDG_CONFIG_HOME='' ignored true)" "dot cli remove ai"
  printf 'fleet\n' >"$WORK/me/.config/dot/parts-off"
  assert_equals "no" "$(HOME="$WORK/me" XDG_CONFIG_HOME='' ignored true)" "another part"

  test_start "switched_off_the_program_and_its_source_go_and_the_threads_stay"
  home="$WORK/home"
  mkdir -p "$home/.local/bin" "$home/.local/share/dot-ai/src" "$home/.local/state/dot/ai/threads"
  touch "$home/.local/bin/dot-ai" "$home/.local/bin/dot" "$home/.local/state/dot/ai/threads/a.jsonl"
  rendered false run_onchange_25-build-dot-ai.sh.tmpl >"$WORK/off.sh"
  HOME="$home" DOTFILES_AI=1 bash "$WORK/off.sh" >/dev/null
  assert_equals "0" "$?" "it ends well"
  left="$(cd "$home" && find . \( -type f -o -name 'dot-ai' \) | sort | tr '\n' ' ')"
  assert_equals "./.local/bin/dot ./.local/state/dot/ai/threads/a.jsonl " "$left" "only the screen is gone"
  HOME="$home" bash "$WORK/off.sh" >/dev/null
  assert_equals "0" "$?" "and again, with nothing there"

  test_start "the_program_with_the_old_name_takes_the_new_one"
  home="$WORK/before"
  mkdir -p "$home/.local/bin"
  printf '#!/bin/sh\necho "the one I had"\n' >"$home/.local/bin/dot-ai-tui"
  chmod +x "${home:?}/.local/bin/dot-ai-tui"
  rendered true run_onchange_25-build-dot-ai.sh.tmpl >"$WORK/on.sh"
  # No source is there, so nothing new can be installed.
  for time in first second; do
    HOME="$home" bash "$WORK/on.sh" >/dev/null 2>&1
    assert_equals "the one I had" "$("$home/.local/bin/dot-ai")" "it still works, the $time time"
    assert_equals "the one I had" "$("$home/.local/bin/dot-ai-tui")" "under both names"
  done

  test_start "a_rollback_of_the_new_name_leaves_the_program_under_the_old_one"
  # dot doctor rollback puts the script of before there, by a rename.
  printf '#!/usr/bin/env bash\n# Dotfiles AI RAG (Retrieval-Augmented Generation)\necho "asks Claude"\n' >"$WORK/script"
  chmod +x "${WORK:?}/script"
  mv -f "$WORK/script" "$home/.local/bin/dot-ai"
  assert_equals "the one I had" "$("$home/.local/bin/dot-ai-tui")" "what is older than 0.2.583 starts that one"

  test_start "a_script_of_before_that_you_changed_makes_room"
  HOME="$home" bash "$WORK/on.sh" >"$WORK/out" 2>&1
  assert_contains "it is now $home/.local/bin/dot-ai.old" "$(cat "$WORK/out")" "it says where it is"
  assert_equals "the one I had asks Claude" "$("$home/.local/bin/dot-ai") $("$home/.local/bin/dot-ai.old")" "and neither is lost"
  rm "$home/.local/bin/dot-ai.old"

  test_start "a_new_program_gets_both_names"
  # In place of an install: another file takes the name, by a rename.
  cat >"$WORK/install" <<'INSTALL'
printf '#!/bin/sh\necho new\n' >"${OUT:?}.new"
chmod +x "${OUT:?}.new"
mv -f "${OUT:?}.new" "${OUT:?}"
INSTALL
  sed -e "/^dot_install_go_helper\$/{r $WORK/install" -e 'd;}' "$WORK/on.sh" >"$WORK/new.sh"
  mkdir -p "$home/.local/share/dot-ai"
  touch "$home/.local/share/dot-ai/Cargo.toml"
  for time in first second; do
    HOME="$home" bash "$WORK/new.sh" >"$WORK/out" 2>&1
    assert_equals "0 new new" "$? $("$home/.local/bin/dot-ai") $("$home/.local/bin/dot-ai-tui")" "the $time time: $(cat "$WORK/out")"
  done
  rm "$home/.local/bin/dot-ai-tui"
  HOME="$home" bash "$WORK/new.sh" >/dev/null 2>&1
  assert_file_not_exists "$home/.local/bin/dot-ai-tui" "who never had the old name does not get it"
  cp -p "$home/.local/bin/dot-ai" "$home/.local/bin/dot-ai-tui"
  HOME="$home" bash "$WORK/off.sh" >/dev/null
  assert_equals "" "$(ls "$home/.local/bin")" "switched off, both names go"
else
  test_skip "chezmoi is not installed"
fi

# opened WORDS...: what `dot ai WORDS` gives the screen, on a terminal.
mkdir -p "$WORK/bin"
printf '#!/bin/sh\necho "screen<$*>"\n' >"$WORK/bin/dot-ai"
chmod +x "${WORK:?}/bin/dot-ai"
opened() {
  local line
  line="$(printf '%q ' bash "$REPO_ROOT/bin/dot" ai "$@")"
  export PATH="$WORK/bin:$PATH" DOTFILES_NO_TUI=0 HOME="$WORK/user"
  if [[ "$(uname)" == Darwin ]]; then
    script -q /dev/null bash -c "$line" </dev/null
  else
    script -qec "$line" /dev/null </dev/null
  fi | tr -d '\r' | sed -n 's/.*\(screen<.*>\).*/\1/p'
}

if command -v script >/dev/null 2>&1; then
  for words in "" -c --continue -r --resume; do
    test_start "dot_ai_${words//-/}_opens_the_screen"
    # shellcheck disable=SC2086
    assert_equals "screen<$words>" "$(opened $words)" "dot ai $words"
    # shellcheck disable=SC2086
    assert_equals "screen<$words>" "$(opened open $words)" "dot ai open $words"
  done

  test_start "the_script_of_before_is_never_opened"
  mv "${WORK:?}/bin/dot-ai" "${WORK:?}/bin/dot-ai-tui"
  printf '#!/bin/sh\n# Dotfiles AI RAG (Retrieval-Augmented Generation)\n: >"%s/asked"\n' "$WORK" >"$WORK/bin/dot-ai"
  chmod +x "${WORK:?}/bin/dot-ai"
  assert_equals "screen<-c>" "$(opened -c)" "the program opens under its old name"
  rm "${WORK:?}/bin/dot-ai-tui"
  out="$(PATH="$WORK/bin:/usr/bin:/bin" HOME="$WORK/user" bash "$REPO_ROOT/bin/dot" ai cost show 2>&1 </dev/null)"
  assert_contains "needs the cockpit binary dot-ai" "$out" "alone it is no program"
  assert_file_not_exists "$WORK/asked" "and it was not started"
else
  test_skip "script is not installed"
fi

print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
