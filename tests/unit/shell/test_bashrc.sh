#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# ~/.bashrc as a person meets it: what an interactive bash has after it, which
# layers it loads and when, and what every bash after the first one gets.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-bashrc.XXXXXX")" && pwd -P)"
# A socket's path has a limit of about 100 characters, so these get short ones.
SOCKS="$(cd "$(mktemp -d /tmp/s.XXXXXX)" && pwd -P)"
trap 'rm -rf "${WORK:?}" "${SOCKS:?}"' EXIT
H="$WORK/home"
LAYERS="$H/.config/shell"
mkdir -p "$LAYERS" "$WORK/bin" "$WORK/tools"
trace_copy "$REPO_ROOT/defaults/dot_bashrc" "$H/.bashrc"
trace_rc "$WORK/rc" "$H/.bashrc"
# Only what the file itself needs: the computer that runs this may have more.
for tool in bash cat chmod date dirname env grep ls mkdir mktemp mv readlink rm sed touch uname; do
  ln -s "$(type -P "$tool")" "$WORK/tools/$tool"
done
printf '#!/bin/sh\necho "nvim $*"\n' >"$WORK/bin/nvim"
chmod +x "${WORK:?}/bin/nvim"

# in_bash CODE [NAME=VALUE...]: what an interactive bash says when it is given
# CODE to run, which is `bash -ic`: no prompt is ever drawn.
in_bash() {
  local code
  code="$(mktemp "$WORK/code.XXXXXX")"
  trace_code "$code" "$1"
  shift
  (cd "$H" && env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/tools" TERM=dumb "$@" \
    "$BASH" --noprofile --rcfile "$WORK/rc" -i -c ". '$code'" 2>&1 </dev/null) | grep -v 'no job control\|cannot set terminal'
}
# typed LINES [NAME=VALUE...]: the same, for lines typed at its prompt.
typed() {
  local lines="$1"
  shift
  (cd "$H" && printf '%s\nexit\n' "$lines" | env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/tools" TERM=dumb "$@" \
    "$BASH" --noprofile --rcfile "$WORK/rc" -i 2>/dev/null)
}

test_start "the_folders_programs_use_are_set"
folders='echo $XDG_CONFIG_HOME $XDG_CACHE_HOME $XDG_DATA_HOME $XDG_STATE_HOME'
assert_equals "$H/.config $H/.cache $H/.local/share $H/.local/state" "$(in_bash "$folders")" "each has its default"
assert_equals "/a /b /c $WORK/d" "$(in_bash "$folders" \
  XDG_CONFIG_HOME=/a XDG_CACHE_HOME=/b XDG_DATA_HOME=/c XDG_STATE_HOME="$WORK/d")" "and what was set stays"

test_start "a_script_gets_the_folders_and_nothing_else"
assert_equals "$H/.config|" "$(cd "$H" && env -i "${TRACE_ENV[@]}" HOME="$H" PATH="$WORK/tools" \
  "$BASH" -c '. ~/.bashrc; echo "$XDG_CONFIG_HOME|${HISTTIMEFORMAT:-}$(alias)"')" "no history, no aliases"

test_start "shell_options_are_on"
want="histappend checkwinsize nocaseglob cdspell cmdhist lithist"
((BASH_VERSINFO[0] < 4)) || want+=" globstar dirspell autocd"
assert_equals "" "$(in_bash "for o in $want; do shopt -q \$o || echo \"\$o is off\"; done")" "and none is unknown to this bash"

test_start "history_is_kept_in_the_state_folder"
rm -rf "${H:?}/.local/state/bash"
out="$(in_bash 'echo "$HISTFILE $HISTSIZE $HISTFILESIZE $HISTCONTROL"')"
assert_equals "$H/.local/state/bash/history 50000 100000 ignoreboth:erasedups" "$out" "with its sizes"
assert_dir_exists "$H/.local/state/bash" "and the folder is made"
typed $'echo kept\npwd\n echo hidden' >/dev/null
assert_contains "echo kept" "$(cat "$H/.local/state/bash/history")" "a command is saved"
assert_not_contains "pwd" "$(cat "$H/.local/state/bash/history")" "one of the small ones is not"
assert_not_contains "hidden" "$(cat "$H/.local/state/bash/history")" "nor one that starts with a space"
assert_contains "%F %T" "$(in_bash 'echo "$HISTTIMEFORMAT"')" "and it is listed with its time"

test_start "the_prompt_names_the_computer_over_ssh"
assert_contains '\u@\h' "$(in_bash 'echo "$PS1"' SSH_CONNECTION="1 2 3 4")" "over ssh"
assert_not_contains '\h' "$(in_bash 'echo "$PS1"')" "not at home"
assert_contains '\w' "$(in_bash 'echo "$PS1"')" "where it names the folder"

test_start "aliases_are_there"
out="$(in_bash alias)"
for want in "ls='ls --color=auto'" "ll='ls -alF'" "la='ls -A'" "l='ls -CF'" "grep='grep --color=auto'" \
  "fgrep='fgrep --color=auto'" "egrep='egrep --color=auto'" "..='cd ..'" "...='cd ../..'" \
  "rm='rm -i'" "cp='cp -i'" "mv='mv -i'"; do
  assert_contains "alias $want" "$out" "$want"
done
assert_not_contains "nvim" "$out" "vim is vim without nvim"
out="$(in_bash alias PATH="$WORK/bin:$WORK/tools")"
assert_contains "alias vim='nvim'" "$out" "and nvim with it"
assert_contains "alias vi='nvim'" "$out" "vi as well"

# The mark against a second read was exported, so each bash that another one
# started took itself for configured.
test_start "a_bash_in_a_bash_is_configured_too"
out="$(in_bash "\"$BASH\" --noprofile --rcfile \"$WORK/rc\" -i -c 'alias ll; echo \"\$PS1\"'")"
assert_contains "ls -alF" "$out" "it has the aliases"
assert_contains '\w' "$out" "and the prompt"
assert_contains "ls -alF" "$(in_bash 'alias ll' BASHRC_SOURCED=1)" "also under a shell from before an update"

test_start "a_shell_reads_the_file_once"
echo 'echo read' >"$H/.bashrc.local"
assert_equals "read" "$(in_bash '. ~/.bashrc')" "however often it is sourced"
rm "$H/.bashrc.local"

test_start "own_settings_come_last"
printf 'alias ll="echo mine"\nHISTSIZE=7\n' >"$H/.bashrc.local"
assert_equals "alias ll='echo mine' 7" "$(in_bash 'echo $(alias ll) $HISTSIZE')" "what .bashrc.local says wins"
rm "$H/.bashrc.local"

# --- The generated layers in ~/.config/shell ---------------------------------
echo 'order=core' >"$LAYERS/00-core-paths.sh"
echo 'order+=" safety"' >"$LAYERS/05-core-safety.sh"
echo 'order+=" colors"' >"$LAYERS/40-ls-colors.sh"
echo 'order+=" functions"; greet() { echo "hello $*"; }' >"$LAYERS/50-logic-functions-core.sh"
echo 'order+=" extra"' >"$LAYERS/51-logic-functions-extra.sh"
echo 'order+=" aliases"; alias hi="echo hi"' >"$LAYERS/90-ux-aliases.sh"
echo 'order+=" lazy"' >"$LAYERS/91-ux-aliases-lazy.sh"
echo 'order+=" secrets"' >"$LAYERS/10-secrets.sh"

test_start "paths_safety_and_secrets_load_at_once_the_rest_at_the_prompt"
assert_equals "core safety secrets" "$(in_bash 'echo $order')" "before the first prompt"
out="$(typed $'echo "loaded: $order."\necho "still: $order. $PROMPT_COMMAND"')"
all="core safety secrets colors functions extra aliases lazy."
assert_contains "loaded: $all" "$out" "at the first prompt, each once"
assert_contains "still: $all" "$out" "and not again at the second"
assert_not_contains "_dotfiles_deferred_precmd" "$out" "the loader took itself off PROMPT_COMMAND"
assert_equals "hooked $all" "$(in_bash 'PROMPT_COMMAND="_dotfiles_deferred_precmd;echo hooked \$order."; _dotfiles_deferred_precmd
  _dotfiles_deferred_precmd; eval "$PROMPT_COMMAND"')" "however often it is called"
assert_contains "ran: yes" "$(typed 'echo "ran: $hooked"' PROMPT_COMMAND='hooked=yes')" "what PROMPT_COMMAND held still runs"

test_start "the_loader_leaves_an_array_as_it_was"
assert_equals "one two" "$(in_bash 'PROMPT_COMMAND=(one two _deferred_hydration); _deferred_hydration; echo ${PROMPT_COMMAND[*]}')" "but for itself"
assert_equals "unset" "$(in_bash 'PROMPT_COMMAND=_deferred_hydration; _deferred_hydration; echo ${PROMPT_COMMAND-unset}')" "nothing stays of one that held only it"

# bash 3.2 has no hook for a command it does not find, and before 4.4 no @Q.
test_start "bash_ic_finds_what_is_not_loaded_yet"
if ((BASH_VERSINFO[0] >= 5)); then
  assert_equals "hi a b  c" "$(in_bash 'hi a "b  c"')" "an alias, with its words as they were"
  assert_equals "hello you" "$(in_bash 'greet you')" "a function"
  assert_equals "bash: nosuch: command not found|127" "$(in_bash 'nosuch x; echo "|$?"' | tr -d '\n')" "what is nowhere is said to be"
fi

test_start "missing_layers_are_no_error"
mv "$LAYERS" "$LAYERS.off"
assert_equals "ok" "$(in_bash 'echo ok')" "nothing is said"
mv "$LAYERS.off" "$LAYERS"

# --- ssh agents ----------------------------------------------------------------
listen() { python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$1"; }

test_start "ssh_uses_the_agent_of_the_session"
listen "$SOCKS/ssh-agent.socket"
assert_equals "$SOCKS/ssh-agent.socket" "$(in_bash 'echo $SSH_AUTH_SOCK' XDG_RUNTIME_DIR="$SOCKS")" "when it runs"
assert_equals "/mine" "$(in_bash 'echo $SSH_AUTH_SOCK' XDG_RUNTIME_DIR="$SOCKS" SSH_AUTH_SOCK=/mine)" "not over one that is set"
assert_equals "" "$(in_bash 'echo $SSH_AUTH_SOCK' XDG_RUNTIME_DIR="$WORK")" "and never one that is not there"

test_start "secretive_is_used_once_its_key_is_in_place"
data="Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data"
mkdir -p "$SOCKS/$data" "$SOCKS/.ssh"
listen "$SOCKS/$data/socket.ssh"
assert_equals "/launchd" "$(in_bash 'echo $SSH_AUTH_SOCK' HOME="$SOCKS" SSH_AUTH_SOCK=/launchd)" "not before"
: >"$SOCKS/.ssh/secretive.pub"
assert_equals "$SOCKS/$data/socket.ssh" "$(in_bash 'echo $SSH_AUTH_SOCK' HOME="$SOCKS" SSH_AUTH_SOCK=/launchd)" "then over launchd's"

test_start "dot_is_found_where_bash_reads_no_profile"
# A ~/.bash_profile, as Fedora gives every new user, keeps bash from ~/.profile.
assert_equals "$H/.local/bin:$WORK/tools" "$(in_bash 'echo "$PATH"')" "~/.local/bin comes first"
assert_equals "$WORK/tools:$H/.local/bin" "$(in_bash 'echo "$PATH"' PATH="$WORK/tools:$H/.local/bin")" "one that is there stays in its place"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
