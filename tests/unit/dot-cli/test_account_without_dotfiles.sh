#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot of a package, in the account of somebody who set up no dotfiles, as on a
# new Beonux: nothing that the dotfiles bring is called a fault, and each
# refusal says what to do next. With chezmoi there, and without.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/no-dotfiles.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" "$WORK/with" "$WORK/without" "$WORK/runtime"
# Every program of the system but chezmoi and the helpers, which are the matter.
for dir in /usr/bin /bin /opt/homebrew/bin /usr/local/bin; do
  for file in "$dir"/*; do
    case "${file##*/}" in chezmoi | dot | dot-*) continue ;; esac
    [[ -e "$WORK/without/${file##*/}" ]] || ln -s "$file" "$WORK/without/${file##*/}"
  done
done
printf '#!/bin/sh\ncase "$1" in source-path) echo "$HOME/.local/share/chezmoi" ;; --version) echo "chezmoi version v2.75.0" ;; *) exit 1 ;; esac\n' >"$WORK/with/chezmoi"
chmod +x "${WORK:?}/with/chezmoi"

# account KIND WORDS...: dot WORDS in that account; KIND says whether chezmoi is there.
account() {
  local path="$WORK/without"
  [[ "$1" == without ]] || path="$WORK/with:$path"
  shift
  (cd "$WORK/home" && env -i HOME="$WORK/home" PATH="$path" USER=new TERM=dumb NO_COLOR=1 XDG_RUNTIME_DIR="$WORK/runtime" \
    "$BASH" "$REPO_ROOT/bin/dot" "$@" </dev/null 2>&1)
}

for kind in with without; do
  test_start "what_needs_the_dotfiles_says_so_$kind"
  for words in "theme list" "theme show" "config status" "config diff" "config export" "ai gateway serve"; do
    # shellcheck disable=SC2086 # the words of a command
    said="$(account "$kind" $words)"
    assert_equals 0 "$(($? == 0))" "dot $words does not claim that it worked"
    assert_contains "dot config init" "$said" "dot $words names the next step"
  done

  test_start "nothing_to_compare_is_no_fault_$kind"
  for words in "doctor drift show" "fleet drift show"; do
    # shellcheck disable=SC2086 # the words of a command
    said="$(account "$kind" $words)"
    assert_equals "0|yes" "$?|$([[ "$said" == *"nothing to compare"*"dot config init"* ]] && echo yes || echo "$said")" "dot $words"
  done

  test_start "a_helper_comes_from_its_own_repository_$kind"
  for pair in "ai policy show|dot-policy" "agent budget show|dot-policy" "ai cost show|dot-ai"; do
    # shellcheck disable=SC2086 # the words of a command
    said="$(account "$kind" ${pair%|*})"
    assert_contains "https://github.com/sebastienrousseau/${pair#*|} says how to get it" "$said" "dot ${pair%|*}"
  done

  test_start "the_dashboard_leaves_the_dotfiles_out_$kind"
  said="$(account "$kind" doctor status)"
  assert_contains "No dotfiles set up here" "$said" "it says so once"
  assert_equals "" "$(grep -E 'Chezmoi|Config: |Config directories|Git working tree' <<<"$said")" "and asks for none of their files"
done

# Nothing needs zsh until dotfiles for it are set up. Linux servers have none,
# a Mac always does, and the status was another one there.
test_start "a_missing_zsh_is_no_failure_without_dotfiles"
rm -f "${WORK:?}/without/zsh"
said="$(account without doctor status --json)"
assert_equals "0|warn" "$?|$(jq -r '.results[] | select(.check == "Zsh installed") | .status' <<<"$said")" "it is a hint"

test_start "with_dotfiles_the_apply_is_the_way"
mkdir -p "$WORK/home/.local/share/chezmoi"
assert_contains "'dot apply' installs it" "$(account with ai policy show)" "dot ai policy show"
assert_contains "Chezmoi" "$(account with doctor status)" "and the dashboard looks at them"
assert_equals "fail" "$(account with doctor status --json | jq -r '.results[] | select(.check == "Zsh installed") | .status')" \
  "a missing zsh is a failure then"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
