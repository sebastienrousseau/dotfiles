#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tmux-sessionizer and the sessions of other computers. A stand-in for ssh runs
# what would run there in a shell of the other computer; the tmux there is a
# real one with a socket of its own.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v tmux >/dev/null 2>&1; then
  echo "SKIP: tmux is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

# Under /tmp: tmux's socket path must fit sun_path.
WORK="$(mktemp -d /tmp/dot-hosts.XXXXXX)"
unset TMUX TMUX_PANE
REAL="$(command -v tmux)"
mkdir -p "$WORK/here" "$WORK/there" "$WORK/home/.local/bin"
end_all() {
  local id
  for id in $("$REAL" -S "$WORK/a9" list-sessions -F '#{session_id}' 2>/dev/null); do "$REAL" -S "$WORK/a9" kill-session -t "$id"; done
  rm -rf "${WORK:?}"
}
trap end_all EXIT

# Here: no session, and each call of tmux and ssh is written down.
printf '#!/bin/sh\necho "tmux $*" >>"%s/calls"\n[ "$1" != has-session ] && [ "$1" != list-sessions ]\n' "$WORK" >"$WORK/here/tmux"
printf '#!/bin/sh\ncat >"%s/offered"\ngrep -a "$PICK" "%s/offered"\n' "$WORK" "$WORK" >"$WORK/here/fzf"
cat >"$WORK/here/ssh" <<STUB
#!/bin/bash
echo "ssh \$*" >>"$WORK/calls"
while [[ "\$1" != -- ]]; do shift; done
case "\$2" in
  a9) PATH="$WORK/there:/usr/bin:/bin" HOME="$WORK/home" exec \${THEIR_SHELL:-sh} -c "\$3" ;;
  empty) exit 1 ;;
  evil) printf 'ok|\$(touch $WORK/made)\n\$(touch $WORK/made)|idle\n\033[2Jx|idle\n-flag;x|idle\ngood|idle\n' ;;
  gone) exit 255 ;;
esac
STUB
printf '#!/bin/sh\nexec "%s" -S "%s/a9" "$@"\n' "$REAL" "$WORK" >"$WORK/there/tmux"
chmod +x "${WORK:?}"/here/* "${WORK:?}"/there/*
"$WORK/there/tmux" -f /dev/null new-session -d -s CLA-harbor "sleep 60"
"$WORK/there/tmux" set-option -t "=CLA-harbor:" @dot_state blocked
"$WORK/there/tmux" new-session -d -s MASTER-harbor "sleep 60"

# picker [NAME=VALUE...] -- ARGS: sets OUT, and CALLS for what it ran.
picker() {
  local -a with=()
  while [[ "$1" != -- ]]; do with+=("$1") && shift; done
  : >"$WORK/calls"
  OUT="$(env HOME="$WORK/home" PATH="$WORK/here:/usr/bin:/bin" NO_COLOR=1 TMUX_SESSIONIZER_DIRS="$WORK/none" \
    ${with[@]+"${with[@]}"} bash "$REPO_ROOT/defaults/dot_local/bin/executable_tmux-sessionizer" "${@:2}" 2>&1)"
  CALLS="$(cat "$WORK/calls")"
}

test_start "no_computer_is_asked_unless_you_want_it"
picker TMUX_SESSIONIZER_HOSTS=a9 -- --list
assert_equals 0 "$(grep -c '^ssh' <<<"$CALLS")" "the list alone asks none"
picker -- --list --remote
assert_equals 0 "$(grep -c '^ssh' <<<"$CALLS")" "nor is one asked when none is named"

test_start "their_sessions_are_listed"
picker "TMUX_SESSIONIZER_HOSTS=gone a9 -oProxyCommand=x" -- --list --remote
assert_equals $'✗\tgone\tdoes not answer\n◉\tCLA-harbor\tblocked  a9\n◉\tMASTER-harbor\t         a9' "$OUT" "with state and computer; one that is off is named"
assert_equals 2 "$(grep -c '^ssh' <<<"$CALLS")" "and an option is no computer"
assert_contains "BatchMode=yes" "$CALLS" "it never asks for a password"
for shell in fish zsh; do
  command -v "$shell" >/dev/null || continue
  picker "THEIR_SHELL=$(command -v "$shell")" TMUX_SESSIONIZER_HOSTS=a9 -- --list --remote
  assert_contains "CLA-harbor" "$OUT" "also where the login shell is $shell"
done

picker TMUX_SESSIONIZER_HOSTS=empty -- --list --remote
assert_equals "" "$OUT" "one without a session adds nothing"

test_start "what_they_answer_is_not_trusted"
picker TMUX_SESSIONIZER_HOSTS=evil -- --list --remote
assert_equals $'◉\tgood\tidle     evil' "$OUT" "only a usual name with a usual state passes"
assert_file_not_exists "$WORK/made" "and nothing of it runs"

test_start "enter_opens_it_there"
printf '#!/bin/sh\nprintf "◉\\tCLA-harbor\\tblocked  a9\\n"\n' >"$WORK/here/fzf"
mkdir -p "$WORK/none/some"
picker TMUX=/x,1,0 --
assert_contains "tmux new-window -n a9 ssh -t -- a9 sh -c '" "$CALLS" "in a new window of this tmux"
assert_contains 'exec tmux attach-session -t "=CLA-harbor:"' "$CALLS" "and joins that session"
picker --
assert_contains "-t -- a9 sh -c '" "$(grep '^ssh' <<<"$CALLS")" "without a tmux here it takes this terminal"
assert_contains "not a terminal" "$OUT" "and tmux there is asked to attach"

test_start "the_preview_asks_no_computer"
picker -- --preview $'◉\tCLA-harbor\tblocked  a9'
assert_equals "On a9:CLA-harbor|" "$OUT|$CALLS" "it only says where it is"
picker -- --preview $'✗\tgone\tdoes not answer'
assert_equals "gone does not answer|" "$OUT|$CALLS" "or that it is off"
mkdir -p "$WORK/projects/harbor" && touch "$WORK/projects/harbor/README"
picker TMUX_SESSIONIZER_DIRS="$WORK/projects" -- --list
picker TMUX_SESSIONIZER_DIRS="$WORK/projects" -- --preview "$(grep harbor <<<"$OUT" | head -n 1)"
assert_equals "README" "$OUT" "a folder shows its files"

test_start "a_computer_that_is_off_opens_nothing"
printf '#!/bin/sh\nprintf "✗\\tgone\\tdoes not answer\\n"\n' >"$WORK/here/fzf"
picker --
assert_equals "" "$OUT$(grep -E '^ssh|^tmux (new-|attach|switch)' <<<"$CALLS")" "enter on it does nothing, without an error"

test_start "a_broken_zoxide_leaves_the_list"
printf '#!/bin/sh\nexit 1\n' >"$WORK/here/zoxide"
chmod +x "$WORK/here/zoxide"
picker -- --list
assert_contains "$WORK/none/some" "$OUT" "the folders are still there"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
