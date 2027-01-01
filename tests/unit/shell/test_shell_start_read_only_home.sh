#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# The first shell of a new person: in a home that cannot be written, zsh and bash
# start without an error and still have their tools; and a prompt that the system
# set up before ~/.zshrc is shown as a prompt, not as the text of its command.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

if ! command -v zsh >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1 || [[ "$(id -u)" == 0 ]]; then
  echo "SKIP: needs zsh and chezmoi, and a user whom a read-only folder stops"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/read-only-home.XXXXXX")" && pwd -P)"
trap 'chmod -R u+w "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
mkdir -p "$H/.config/zsh/rc.d" "$H/.config/shell" "$WORK/bin" "$WORK/render" "$WORK/run"
: >"$WORK/chezmoi.toml"
render() {
  env -i HOME="$WORK/render" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$WORK/state.boltdb" \
    execute-template <"$REPO_ROOT/defaults/$1"
}
render dot_config/zsh/dot_zshrc.tmpl >"$H/.config/zsh/.zshrc"
render dot_config/zsh/rc.d/30-options.zsh.tmpl >"$H/.config/zsh/rc.d/30-options.zsh"
# As the shells of an account with the dotfiles: without the /etc/zsh/zshrc of Ubuntu.
cat "$REPO_ROOT/defaults/dot_config/zsh/dot_zshenv" >"$H/.config/zsh/.zshenv"
trace_copy "$REPO_ROOT/defaults/dot_bashrc" "$H/.bashrc"
trace_copy "$REPO_ROOT/defaults/dot_config/shell/40-ls-colors.sh" "$H/.config/shell/40-ls-colors.sh"

# tool NAME LINE...: a program that prints these lines.
tool() {
  { echo '#!/bin/sh' && printf 'echo "%s"\n' "${@:2}"; } >"$WORK/bin/$1"
  chmod +x "${WORK:?}/bin/$1"
}
# Two whose init leaves a trace, and some whose completions are kept in a file.
tool starship "starship_is_here=yes"
tool zoxide "zoxide_is_here=yes"
tool dircolors "LS_COLORS=from-the-tool; export LS_COLORS"
for name in gh just chezmoi kubectl mise; do tool "$name" ""; done

# bash sets its tools up with the first prompt, which a command does not have.
TOOLS='[ -z "${BASH_VERSION:-}" ] || _deferred_hydration'
# start SHELL CODE: what an interactive shell says, its errors with it.
start() {
  (cd "$WORK" && env -i HOME="$H" ZDOTDIR="$H/.config/zsh" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb \
    XDG_RUNTIME_DIR="$WORK/run" "$1" -ic "$TOOLS; $2" 2>&1 </dev/null) |
    grep -v -e 'no job control' -e 'cannot set terminal process group' -e 'Inappropriate ioctl'
}
CHECK='. "$HOME/.config/shell/40-ls-colors.sh"; echo "$starship_is_here|${LS_COLORS%%:*}"'

test_start "a_read_only_home_gives_no_error"
chmod -R a-w "$H"
for shell in bash zsh; do
  assert_equals "yes|from-the-tool" "$(start "$shell" "$CHECK")" "$shell: quiet, and its tools are there"
  assert_equals "$WORK/run/starship" "$(start "$shell" 'echo "$STARSHIP_CACHE"')" "$shell: starship logs elsewhere"
done
chmod -R u+w "$H"

test_start "a_home_that_can_be_written_keeps_what_the_tools_said"
for shell in bash zsh; do
  assert_equals "yes|from-the-tool" "$(start "$shell" "$CHECK")" "$shell says the same"
  assert_file_exists "$H/.cache/$shell/starship-init.$shell" "and keeps it"
  assert_equals "" "$(start "$shell" 'echo "${STARSHIP_CACHE:-}"')" "starship logs where it always does"
done

test_start "a_prompt_the_system_has_set_up_is_shown_as_a_prompt"
cat >"$WORK/system.sh" <<'EOF'
prompt_starship_precmd() { :; }
setopt promptsubst
PROMPT='$(echo drawn)'
EOF
# As /etc/zsh/zprofile of Arch Linux reads /etc/profile: zsh takes the option back.
printf "emulate sh -c 'source %s'\n" "$WORK/system.sh" >"$H/.config/zsh/.zprofile"
out="$(env -i HOME="$H" ZDOTDIR="$H/.config/zsh" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb \
  zsh -ilc 'print -rP -- "$PROMPT"' 2>/dev/null </dev/null)"
assert_equals "drawn" "$out" "not the text of its command"

print_summary
