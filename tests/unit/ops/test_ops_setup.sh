#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/ops/setup.sh asks for the preferences, with gum (a stub that logs
# the questions and answers from the environment) or typed on stdin without
# it. A second run backs up the first one's file, and chezmoi runs only
# after a yes. Everything is written under a mktemp XDG_CONFIG_HOME.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SETUP="$REPO_ROOT/scripts/ops/setup.sh"
WORK="$(mktemp -d -t dot-setup.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
# Only what the script needs: the host's gum and chezmoi must not be found.
HOST="$WORK/host"
GUM="$WORK/gum"
APPLY="$WORK/apply"
mkdir -p "$HOST" "$GUM" "$APPLY" "$WORK/home"
for tool in bash cat cp date dirname mkdir; do
  ln -s "$(type -P "$tool")" "$HOST/$tool"
done
printf '#!/bin/sh\necho "chezmoi $*" >>"%s"\n' "$WORK/calls" >"$APPLY/chezmoi"
# gum: `choose ... --header Q choices...` prints the first choice; `confirm Q`
# is a no when $NO is part of the question.
cat >"$GUM/gum" <<EOF
#!/usr/bin/env bash
if [[ "\$1" == confirm ]]; then
  echo "confirm \$2" >>"$WORK/questions"
  [[ -z "\${NO:-}" || "\$2" != *"\$NO"* ]]
  exit
fi
while [[ "\$1" != --header ]]; do shift; done
echo "choose \$2: \$3" >>"$WORK/questions"
echo "\$3"
EOF
chmod +x "$GUM/gum" "$APPLY/chezmoi"

# setup PATH ANSWERS: run it; sets OUT, RC, CALLS and QUESTIONS.
setup() {
  : >"$WORK/calls"
  : >"$WORK/questions"
  RC=0
  OUT="$(printf '%b' "$2" | PATH="$1" HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" NO_COLOR=1 \
    bash "$SETUP" 2>&1)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
  QUESTIONS="$(cat "$WORK/questions")"
}

test_start "gum_asks_every_question"
setup "$GUM:$APPLY:$HOST" ""
assert_equals "0" "$RC" "exits 0"
assert_equals 'choose Select profile: laptop
confirm Enable Zsh config?
confirm Enable Neovim config?
confirm Enable tmux config?
confirm Enable GUI extras (fonts/themes)?
confirm Enable secrets integration?
choose Alias profile: standard
confirm Enable strict alias governance?
choose Secrets provider: auto
choose Theme: macos-ai-dark
confirm Apply dotfiles now?' "$QUESTIONS" "in order, the default first"
assert_contains "Updated $WORK/config/" "$OUT" "the config is written under XDG_CONFIG_HOME"
assert_not_contains "Backup" "$OUT" "there was none to back up"
assert_equals "chezmoi apply" "$CALLS" "yes applies the dotfiles"

test_start "a_second_run_backs_up_the_first"
NO="Apply dotfiles" setup "$GUM:$APPLY:$HOST" ""
assert_equals "0" "$RC" "exits 0"
assert_contains "Backup" "$OUT" "says where the old file went"
assert_empty "$CALLS" "no does not apply"

test_start "a_no_to_every_feature_is_accepted"
NO="Enable" setup "$GUM:$APPLY:$HOST" ""
assert_equals "0" "$RC" "exits 0"
assert_equals "11" "$(grep -c . <<<"$QUESTIONS")" "and the other questions are still asked"

test_start "apply_without_chezmoi_says_so"
setup "$GUM:$HOST" ""
assert_equals "0" "$RC" "exits 0"
assert_contains "Not installed" "$OUT" "names the missing chezmoi"

# choose_typed ANSWERS: choose alone, without gum; sets RC, and CHOSEN and ASKED
# from its stdout and stderr.
choose_typed() {
  RC=0
  CHOSEN="$(printf '%b' "$1" | PATH="$HOST" HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" NO_COLOR=1 \
    bash -c 'source "$1"; choose "Select profile" laptop desktop' _ "$SETUP" 2>"$WORK/asked")" || RC=$?
  ASKED="$(cat "$WORK/asked")"
}

# The question went to stdout with the answer, and so into the config.
test_start "without_gum_only_the_choice_is_the_answer"
choose_typed '2\n'
assert_equals "0:desktop" "$RC:$CHOSEN" "stdout is the choice alone"
assert_contains "Select profile" "$ASKED" "the question is on stderr"
assert_contains "1) laptop" "$ASKED" "with the menu"
choose_typed '9\nno\n1\n'
assert_equals "0:laptop" "$RC:$CHOSEN" "a number that is not in the menu is asked again"
choose_typed ''
assert_equals "1:" "$RC:$CHOSEN" "no answer at all is a failure"

# profile, five features, alias profile, strict mode, provider, theme, apply
test_start "without_gum_the_answers_are_typed"
setup "$APPLY:$HOST" '1\ny\nn\nY\n\ny\n1\nn\n1\n1\ny\n'
assert_equals "0" "$RC" "exits 0"
assert_contains "4) minimal" "$OUT" "the choices are a numbered menu"
assert_equals "chezmoi apply" "$CALLS" "a typed y applies"
setup "$APPLY:$HOST" '1\ny\nn\nY\n\ny\n1\nn\n1\n1\n\n'
assert_equals "0:" "$RC:$CALLS" "an empty answer is a no"

print_summary
