#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The first prompt of a new bash is the configured one. .bashrc loads starship,
# direnv and the rest just before that prompt, and their hooks only ran from
# the second one on: the first was a plain "~$".
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H" "$WORK/bin"
trace_copy "$REPO_ROOT/defaults/dot_bashrc" "$H/.bashrc"
trace_rc "$WORK/rc" "$H/.bashrc"
# Like the real one: a function that sets PS1 before each prompt, and keeps
# what PROMPT_COMMAND held.
cat >"$WORK/bin/starship" <<'EOF'
#!/bin/sh
cat <<'INIT'
starship_precmd() {
  local status="$? ${PIPESTATUS[*]}"
  eval "${STARSHIP_PROMPT_COMMAND:-:}"
  PS1="[$status] starship> "
}
STARSHIP_PROMPT_COMMAND="${PROMPT_COMMAND:-}"
PROMPT_COMMAND=starship_precmd
INIT
EOF
chmod +x "${WORK:?}/bin/starship"

# prompts [VAR=value...]: what an interactive bash prints for its prompts while
# it reads two commands, `:` and `exit`, after those that COMMANDS names.
prompts() (
  cd "$H" || exit
  first=""
  for word in "$@"; do [[ "$word" != COMMANDS=* ]] || first="${word#COMMANDS=}"; done
  printf '%s:\nexit\n' "$first" | env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb "$@" \
    "$BASH" --noprofile --rcfile "$WORK/rc" -i 2>&1 >/dev/null | tr '\n' ' '
)

test_start "the_first_prompt_is_starship_s"
out="$(prompts)"
assert_equals "2" "$(grep -o 'starship> ' <<<"$out" | grep -c .)" "both prompts are drawn by starship: $out"

# The look for the hook left a 1, which starship drew as a failed command.
test_start "the_first_prompt_shows_no_error"
assert_equals "[0 0] starship>" "$(grep -oE '\[[0-9 ]*\] starship>' <<<"$out" | head -n 1)" "nothing has run yet, so nothing failed"

test_start "a_hook_that_was_there_before_still_runs"
out="$(prompts PROMPT_COMMAND='echo hooked >&2')"
assert_equals "2" "$(grep -o 'hooked' <<<"$out" | grep -c .)" "the one from the environment, once a prompt"
assert_equals "2" "$(grep -o 'starship> ' <<<"$out" | grep -c .)" "and starship draws both prompts: $out"

# A terminal or a tool adds its hook in the start file, behind ours. Ours then
# stayed, loaded everything at each prompt and hid that `false` had failed.
mkdir -p "$WORK/count"
printf '#!/bin/sh\necho x >>"$HOME/loads"\necho "_direnv_hook() { return \\$?; }"\n' >"$WORK/count/direnv"
chmod +x "${WORK:?}/count/direnv"
cp "$WORK/rc" "$WORK/rc.plain"
hooks=('PROMPT_COMMAND="${PROMPT_COMMAND};later"' 'PROMPT_COMMAND="${PROMPT_COMMAND}"$'"'\\n'"'"later"')
((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 501)) || hooks+=('PROMPT_COMMAND+=(later)' 'PROMPT_COMMAND+=(later) # after a list')
for hook in "${hooks[@]}"; do
  test_start "a_hook_that_comes_later_changes_nothing: $hook"
  before=""
  [[ "$hook" != *list ]] || before='PROMPT_COMMAND=(true true)'
  { echo "$before" && cat "$WORK/rc.plain" && printf 'later() { echo later >&2; }\n%s\n' "$hook"; } >"$WORK/rc"
  : >"$H/loads"
  out="$(prompts EVALCACHE_DISABLE=true PATH="$WORK/count:$WORK/bin:/usr/bin:/bin" COMMANDS=$'false\n')"
  assert_equals "[0 0] [1 1] [0 0] " "$(grep -oE '\[[0-9 ]*\] starship>' <<<"$out" | sed 's/starship>//' | tr -d '\n')" "the exit status of each command: $out"
  assert_equals "1" "$(grep -c . "$H/loads")" "the tools are loaded once"
  assert_equals "3" "$(grep -o 'later' <<<"$out" | grep -c .)" "and that hook runs at each prompt"
done
cp "$WORK/rc.plain" "$WORK/rc"

test_start "direnv_loads_before_the_first_prompt"
mkdir -p "$WORK/direnv"
printf '#!/bin/sh\necho "_direnv_hook() { echo loaded >&2; }; PROMPT_COMMAND=(_direnv_hook \\"\\${PROMPT_COMMAND[@]}\\")"\n' >"$WORK/direnv/direnv"
chmod +x "${WORK:?}/direnv/direnv"
out="$(prompts PATH="$WORK/direnv:$WORK/bin:/usr/bin:/bin")"
assert_equals "loaded" "$(grep -oE 'loaded|starship>' <<<"$out" | head -n 1)" "its hook runs first: $out"
assert_equals "2" "$(grep -o 'starship> ' <<<"$out" | grep -c .)" "and starship still draws both"

test_start "without_starship_the_plain_prompt_stays"
rm "${WORK:?}/bin/starship"
if ! env -i PATH=/usr/bin:/bin bash -c 'command -v starship' >/dev/null; then
  assert_contains '$ ' "$(prompts)" "nothing else changes it"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
