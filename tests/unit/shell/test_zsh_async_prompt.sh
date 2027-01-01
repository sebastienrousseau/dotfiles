#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The zsh prompt does not wait for starship or mise (rc.d/25-async-prompt.zsh).
#
# starship ran twice and mise once before every prompt: 60 to 220 ms after each
# command. Drives the rendered zshrc in a pseudo-terminal (zsh/zpty) against a
# starship that takes 0.6 s and a mise whose hook takes 0.6 s, both of which log
# how they were called.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v zsh >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1 ||
  ! zsh -fc 'zmodload zsh/zpty' 2>/dev/null; then
  echo "SKIP: zsh with zsh/zpty or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
ZSH_BIN="$(command -v zsh)"
H="$SANDBOX/home"
LOG="$SANDBOX/log"
mkdir -p "$H/.config/zsh/rc.d" "$SANDBOX/bin" "$SANDBOX/sys" "$SANDBOX/render-home" \
  "$H/one" "$H/two" "$H/"'$(touch pwned)'
: >"$SANDBOX/chezmoi.toml"
env -i HOME="$SANDBOX/render-home" PATH="$PATH" \
  chezmoi --config "$SANDBOX/chezmoi.toml" --source "$REPO_ROOT/defaults" \
  --persistent-state "$SANDBOX/state.boltdb" execute-template \
  <"$REPO_ROOT/defaults/dot_config/zsh/dot_zshrc.tmpl" >"$H/.config/zsh/.zshrc"
cp "$REPO_ROOT/defaults/dot_config/zsh/rc.d/25-async-prompt.zsh" "$H/.config/zsh/rc.d/"
printf 'setopt noclobber\nbindkey -v\n' >"$H/.config/zsh/rc.d/30-options.zsh"

# Its init has the shape of the real one: hooks, a keymap widget, and three
# prompts that run starship.
cat >"$SANDBOX/bin/starship" <<EOF
#!/bin/sh
echo "starship \$*" >>"$LOG"
case "\$1 \$*" in
  init*) cat <<'INIT'
prompt_starship_precmd() { STARSHIP_CMD_STATUS=\$?; STARSHIP_JOBS_COUNT=0; }
precmd_functions+=(prompt_starship_precmd)
# Name asked for by Starship.
starship_zle-keymap-select() { zle reset-prompt; }
zle -N zle-keymap-select starship_zle-keymap-select
setopt promptsubst
PROMPT='\$('$SANDBOX/bin/starship' prompt --keymap="\${KEYMAP:-}" --status="\${STARSHIP_CMD_STATUS:-}")'
RPROMPT='\$('$SANDBOX/bin/starship' prompt --right --status="\${STARSHIP_CMD_STATUS:-}")'
PROMPT2="\$($SANDBOX/bin/starship prompt --continuation)"
INIT
    ;;
  *--continuation*) printf '%s' 'more> ' ;;
  *--right*) printf 'RIGHT' ;;
  *) /bin/sleep 0.6; while [ -e '$SANDBOX/hold' ]; do /bin/sleep 0.05; done; printf 'STAR[%s]> ' "\${PWD##*/}" ;;
esac
EOF
cat >"$SANDBOX/bin/mise" <<EOF
#!/bin/sh
echo "mise \$*" >>"$LOG"
case "\$1" in
  activate) /bin/cat <<'INIT'
_mise_hook() {
  eval "\$($SANDBOX/bin/mise hook-env --shell-pid \$\$ -s zsh "\$@")";
}
_mise_hook_precmd() { _mise_hook --reason precmd; }
_mise_hook_chpwd() { _mise_hook --reason chpwd; }
autoload -Uz add-zsh-hook
add-zsh-hook precmd _mise_hook_precmd
add-zsh-hook chpwd _mise_hook_chpwd
INIT
    ;;
  hook-env) /bin/sleep 0.6; while [ -e '$SANDBOX/hold' ]; do /bin/sleep 0.05; done
    # Like mise: nothing to say when nothing has changed.
    new="\${PWD##*/}-\$(cat "$SANDBOX/version")"
    [ "\$new" = "\$FROM_MISE" ] || echo "export FROM_MISE='\$new'"
    ;;
esac
EOF
echo 1 >"$SANDBOX/version"
chmod +x "${SANDBOX:?}/bin/starship" "${SANDBOX:?}/bin/mise"
# The system's commands, without the tools a distribution may put there.
for p in /usr/bin/* /bin/*; do
  n="${p##*/}"
  case "$n" in mise | atuin | starship | zoxide | direnv) continue ;; esac
  [[ -e "$SANDBOX/sys/$n" ]] || ln -s "$p" "$SANDBOX/sys/$n"
done

cat >"$SANDBOX/drive.zsh" <<'EOF'
zmodload zsh/zpty zsh/datetime
H=$1 LOG=$2 BIN=$3 ZSH_BIN=$4 SYS=$5 SANDBOX=$6 ASYNC=$7
cd $H/one
zpty -b S env -i HOME=$H ZDOTDIR=$H/.config/zsh PATH=$BIN:$SYS TERM=xterm \
  COLUMNS=100 LINES=30 DOTFILES_PROMPT_ASYNC=$ASYNC $ZSH_BIN -d -i
# expect <pattern>: read until the new output matches; prints the seconds taken.
expect() {
  local t0=$EPOCHREALTIME chunk
  buf=""
  while [[ $buf != $~1 ]]; do
    if zpty -rt S chunk 2>/dev/null; then buf+=$chunk; else sleep 0.01; fi
    (( EPOCHREALTIME - t0 > 15 )) && { print -r -- "TIMEOUT waiting for $1, and saw ${(qqqq)buf}"; took=99; return 1; }
  done
  took=$(( EPOCHREALTIME - t0 ))
}
# pump <seconds>: wait, and read what comes, as a terminal does. On macOS zsh
# stands still while its output is unread: it waits for the terminal to take it
# before it changes the terminal's mode.
pump() {
  local t0=$EPOCHREALTIME junk
  while (( EPOCHREALTIME - t0 < $1 )); do zpty -rt S junk 2>/dev/null || sleep 0.01; done
}
say() { print -r -- "$1=$2"; }
fast() { (( took < 0.5 )) && print yes || print "no, $took s"; }
[[ $ASYNC == 1 ]] || { expect '*STAR\[one\]> *'; say sync_prompt "${buf[(r)➜]:-starship alone}"; zpty -d S; exit; }

expect '*➜*'
say first_answered "${(M)$(<$LOG)%prompt --terminal*}"
expect '*STAR\[one\]> *'; say filled_in yes
pump 1
zpty -w S 'print -r -- "EN""V=$FROM_MISE."'; expect '*ENV=*.*'
expect '*> *'; say again "$(fast)"
pump 1.5

# Enter on an empty line, three times before either has answered: both wait
# until "hold" is gone, however slow this machine is.
count() { grep -c -- "$1" $LOG; }
# reaches <count> <pattern>: wait until the log has that many, then a second
# for one too many.
reaches() {
  local t0=$EPOCHREALTIME
  while (( $(count "$2") < $1 && EPOCHREALTIME - t0 < 15 )); do pump 0.05; done
  pump 1
}
star=$(count '^starship prompt --terminal') mise=$(count '^mise hook-env')
: >| $SANDBOX/hold
zpty -w -n S $'\n\n\n'
reaches $(( star + 1 )) '^starship prompt --terminal'; reaches $(( mise + 1 )) '^mise hook-env'
say empty_starship $(( $(count '^starship prompt --terminal') - star ))
say empty_mise $(( $(count '^mise hook-env') - mise ))
rm -f $SANDBOX/hold; pump 1.5

# mise's answer changes, and a command is typed before the hook has given it.
print 2 >| $SANDBOX/version
zpty -w S ':'; expect '*> *'
zpty -w S 'print -r -- "EN""V=$FROM_MISE."'; expect '*ENV=*.*'
say typed_early "${${buf##*ENV=}%%.*}"
pump 1.5
zpty -w S 'cd ../two; print -r -- "EN""V=$FROM_MISE."'; expect '*ENV=*.*'
say same_line "${${buf##*ENV=}%%.*}"
expect '*➜*'; say new_directory "$(fast)"
expect '*STAR\[two\]> *'
zpty -w S false; expect '*STAR\[two\]> *'; reaches 1 '--status=1 '
say status "$(count '--status=1 ')"
zpty -w -n S $'\e'; reaches 1 '--keymap=vicmd '
say keymap "$(count '--keymap=vicmd ')"
zpty -w -n S 'i'; pump 0.2
zpty -w S "cd '../\$(touch pwned)'"; expect '*STAR\[?\(touch pwned\)\]> *'; say odd_name "$?"
pump 0.3
say continuation "$(grep -c -- --continuation $LOG)"
zpty -w S exit; zpty -d S
EOF

drive() { "$ZSH_BIN" -f "$SANDBOX/drive.zsh" "$H" "$LOG" "$SANDBOX/bin" "$ZSH_BIN" "$SANDBOX/sys" "$SANDBOX" "$1" 2>&1; }
field() { printf '%s\n' "$out" | sed -n "s/^$1=//p" | tail -n 1; }

: >"$LOG"
out="$(drive 1)"

test_start "the_prompt_comes_before_starship_answers"
assert_not_contains "TIMEOUT" "$out" "every step was seen"
assert_equals "yes" "$(field filled_in)" "starship's prompt replaces the first one"
assert_equals "yes" "$(field again)" "in the same directory the last prompt is there at once"
assert_equals "yes" "$(field new_directory)" "and in a new one, a plain prompt"

test_start "an_empty_line_asks_nothing_again"
assert_equals "1" "$(field empty_starship)" "starship is not started again while it works"
assert_equals "1" "$(field empty_mise)" "nor is mise"

test_start "starship_gets_what_it_shows"
assert_equals "1" "$(field status)" "the failed command's status, once"
assert_equals "1" "$(field keymap)" "and a switch to vi command mode, once"
assert_equals "1" "$(field continuation)" "the continuation prompt is asked for once and cached"

test_start "the_right_prompt_only_if_configured"
assert_equals "0" "$(grep -c -- '--right' "$LOG")" "no right_format, no second starship"

test_start "a_command_never_runs_in_an_old_environment"
assert_equals "one-2" "$(field typed_early)" "one typed before mise has answered waits for it"
assert_equals "two-2" "$(field same_line)" "and the rest of a cd line has the new directory's"

test_start "a_directory_name_is_not_run"
assert_equals "0" "$(field odd_name)" "it is shown"
assert_equals "" "$(find "$H" -name pwned)" "and nothing in it runs"

test_start "a_right_prompt_is_shown_when_configured"
printf 'x = 1\nright_format = "$time"\n' >"$H/.config/starship.toml"
: >"$LOG"
out="$(drive 1)"
assert_equals "true" "$([[ "$(grep -c -- '--right' "$LOG")" -ge 1 ]] && echo true)" "starship is asked for it"

test_start "it_can_be_turned_off"
out="$(drive 0)"
assert_equals "starship alone" "$(field sync_prompt)" "DOTFILES_PROMPT_ASYNC=0 waits for starship, as before"

print_summary
