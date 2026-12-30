#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# What atuin saves in bash: each command once, under its own name, from the
# first one on. Its hook reads the last entry of bash's history, so after a
# command that HISTIGNORE left out (pwd, exit) it saved the one before again.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H/.local/state/bash" "$WORK/bin"
trace_copy "$REPO_ROOT/defaults/dot_bashrc" "$H/.bashrc"
trace_rc "$WORK/rc" "$H/.bashrc"
# The part of atuin's hook (bash-preexec) that matters here: it goes on
# PROMPT_COMMAND's end, installs itself when that runs, and then takes the first
# command after a prompt for a typed one.
cat >"$WORK/bin/atuin" <<'EOF'
#!/bin/sh
[ "$1 $2" = "init bash" ] || exit 0
cat <<'INIT'
__bp_typed=""
__bp_debug() {
  [[ -n "$__bp_typed" ]] || return 0
  __bp_typed=""
  local line
  line="$(HISTTIMEFORMAT='' builtin history 1)"
  printf '%s\n' "${line#*[0-9][* ] }" >>"$SAVED"
}
__bp_install() {
  [[ "${PROMPT_COMMAND[*]}" != *__bp_typed=on* ]] || return 1
  trap __bp_debug DEBUG
  local i
  for i in "${!PROMPT_COMMAND[@]}"; do PROMPT_COMMAND[i]="${PROMPT_COMMAND[i]//__bp_install/:}"; done
  if ((${#PROMPT_COMMAND[@]} > 1)); then
    PROMPT_COMMAND+=(__bp_typed=on)
  else
    PROMPT_COMMAND="$PROMPT_COMMAND"$'\n__bp_typed=on'
  fi
  __bp_typed=on
}
declare -ft __bp_install
PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND$'\n'}__bp_install"
INIT
EOF
chmod +x "${WORK:?}/bin/atuin"

# saved [VAR=value...]: what atuin is told to save, on one line, while an
# interactive bash with an older history reads five commands.
saved() (
  cd "$H" || exit
  printf 'from another session\n' >"$H/.local/state/bash/history"
  : >"$WORK/saved"
  printf 'echo one\npwd\necho two\necho two\nexit\n' |
    env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb SAVED="$WORK/saved" "$@" \
      "$BASH" --noprofile --rcfile "$WORK/rc" -i >/dev/null 2>&1
  tr '\n' '|' <"$WORK/saved"
)
ALL='echo one|pwd|echo two|echo two|exit|'

test_start "each_command_is_saved_once_from_the_first"
assert_equals "$ALL" "$(saved)" "also those that HISTIGNORE lists"

# A system's own .bashrc sets the window title like this. Run after atuin's
# hook, it passed for a typed command, and an older one was saved.
test_start "what_runs_before_a_prompt_is_not_a_command"
assert_equals "$ALL" "$(saved PROMPT_COMMAND='printf "\033]0;%s\007" title')" "nothing from the other session"

# Fedora's /etc/bashrc makes PROMPT_COMMAND an array, which bash runs from 5.1 on.
if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] >= 501)); then
  test_start "with_an_array_the_loader_runs_once"
  cp "$H/.bashrc" "$H/plain"
  {
    echo 'PROMPT_COMMAND=(":" "printf title")'
    cat "$H/plain"
    cat <<'EOF'
trap 'echo "at the end: ${PROMPT_COMMAND[*]}" >"$SAVED.end"' EXIT
EOF
  } >"$H/.bashrc"
  assert_equals "$ALL" "$(saved)" "and each command is saved once"
  end="$(cat "$WORK/saved.end")"
  assert_contains "at the end: " "$end" "PROMPT_COMMAND was looked at"
  assert_not_contains "_deferred_hydration" "$end" "the loader took itself off it"
  cp "$H/plain" "$H/.bashrc"
fi

# On a PATH of its own: the computer that runs this may have atuin.
test_start "without_atuin_bash_still_leaves_them_out"
mkdir "$WORK/tools"
for tool in mkdir cat date uname stat chmod mv rm; do ln -s "$(command -v "$tool")" "$WORK/tools/$tool"; done
out="$(cd "$H" && printf 'pwd\necho "ignored: $HISTIGNORE"\nexit\n' |
  env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/tools" TERM=dumb "$BASH" --noprofile --rcfile "$WORK/rc" -i 2>/dev/null)"
assert_contains "ignored: ls:cd:" "$out" "HISTIGNORE is as before"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
