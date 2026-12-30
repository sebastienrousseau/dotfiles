#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A question whose default is No must be answered No by Enter, with gum as
# without it. Every such call in the tree is asked on a pseudo-terminal, with
# a gum that records its arguments: gum itself selects Yes unless told
# otherwise, so a call that does not say so deletes on Enter.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "${WORK:?}/stubs"
# Like gum: Enter takes the default, which is Yes unless --default=false.
cat >"${WORK:?}/stubs/gum" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == confirm ]] || exit 0
printf '%s\n' "$*" >>"$GUM_CALLS"
printf 'ASKED'
read -r _ </dev/tty
case " $* " in *" --default=false "*) exit 1 ;; esac
exit 0
STUB
chmod +x "${WORK:?}/stubs/gum"
unset CI NO_COLOR DOTFILES_NONINTERACTIVE DOTFILES_ACCESSIBILITY DOTFILES_NO_TUI

# ask CALL: run the shell words CALL after ui.sh, on a terminal, and press
# Enter at the question; prints ANSWER=YES or ANSWER=NO.
ask() {
  : >"${WORK:?}/calls"
  cat >"${WORK:?}/ask.sh" <<EOF
source "$REPO_ROOT/lib/dot/ui.sh"
set -- "Go on?" target
if $1; then echo ANSWER=YES; else echo ANSWER=NO; fi
EOF
  GUM_CALLS="$WORK/calls" PATH="$WORK/stubs:$PATH" TERM=xterm-256color \
    python3 "$REPO_ROOT/tests/framework/pty_run.py" --timeout 20 \
    --after ASKED --send '\r' -- "${BASH:-bash}" "$WORK/ask.sh" |
    grep -aoE 'ANSWER=(YES|NO)'
}

test_start "ui_confirm_default_yes_with_gum"
assert_equals "ANSWER=YES" "$(ask 'ui_confirm "Go on?"')" "Enter takes the default, Yes"

test_start "ui_confirm_default_no_with_gum"
assert_equals "ANSWER=NO" "$(ask 'ui_confirm "Destroy?" n')" "Enter takes the default, No"
assert_equals "confirm --default=false Destroy?" "$(cat "$WORK/calls")" "gum is told the default"

test_start "ui_confirm_default_no_as_a_word"
assert_equals "ANSWER=NO" "$(ask 'ui_confirm "Destroy?" No')" "No, N and n all mean No"

# Every call in the tree with a No default, as it is written there.
calls="$(cd "$REPO_ROOT" && grep -rhoE '^[^#]*ui_confirm "[^"]*" "?[nN][oO]?"?' \
  bin lib/dot plugins scripts | grep -oE 'ui_confirm .*' | sort -u)"

test_start "ui_confirm_callers_found"
assert_not_empty "$calls" "the calls with a No default were found"

while IFS= read -r call; do
  test_start "ui_confirm_caller: $call"
  assert_equals "ANSWER=NO" "$(ask "$call")" "Enter means No"
done <<<"$calls"

print_summary
