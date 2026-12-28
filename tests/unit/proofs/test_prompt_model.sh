#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# proofs/Dotfiles/Prompt.lean says what a prompt shows and which environment a
# command gets, in whatever order mise and starship answer. Here
# rc.d/25-async-prompt.zsh runs in an interactive zsh, and each answer comes
# when the row says so.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-prompt.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
if ! command -v zsh >/dev/null 2>&1 || ! zsh -fc 'zmodload zsh/zpty' 2>/dev/null; then
  echo "  zsh with zsh/zpty unavailable: skipped"
  echo "RESULTS:0:0:0"
  exit 0
fi

mkdir -p "$WORK/0" "$WORK/1"
cat >"$WORK/starship" <<'EOF'
#!/bin/sh
for arg; do case "$arg" in --status=*) status="${arg#*=}" ;; esac; done
printf 'full(%s,%s)' "${PWD##*/}" "$status"
EOF
chmod +x "$WORK/starship"
# Runs in the interactive shell. zle calls the handlers when it is idle; its
# stand-in here leaves that to the row.
cat >"$WORK/replay.zsh" <<'EOF'
WORK=$1 VECTORS=$2 CODE=$3
mise_says() { print -r -- "ENV_IS=${PWD:t}:$(<$WORK/config)"; }
_mise_hook() {
  eval "$(mise_says "$@")";
}
_mise_hook_precmd() { _mise_hook --reason precmd; }
_dotfiles_add_precmd() { :; }
_dotfiles_add_preexec() { :; }
preexec_functions=()
zle() { return 1; }
source $CODE
PROMPT='$('$WORK/starship' prompt --status=x)'
STARSHIP_CONFIG=/nonexistent
_dot_async_prompt
_dot_async_mise

answer() {
  local fd=${_DOT_ASYNC_FD[$1]:-}
  [[ -z "$fd" ]] || _dot_async_ready $fd
}
one() {
  case $1 in
    p*)
      STARSHIP_CMD_STATUS=${1#p}
      _mise_hook_precmd
      _dot_prompt_precmd
      ;;
    m) answer mise ;;
    s) answer prompt ;;
    c*)
      _dot_async_settle
      seen+=($ENV_IS)
      [[ $1 != ce* ]] || print $(( $(<$WORK/config) + 1 )) >|$WORK/config
      [[ $1 != *1 ]] || { cd -q $WORK/1; _mise_hook --reason chpwd; }
      ;;
  esac
}
while IFS= read -r line; do
  row=${line%%$'\t'*}
  _dot_async_drop mise; _dot_async_drop prompt
  cd -q $WORK/0
  print 0 >|$WORK/config
  ENV_IS=0:0 STARSHIP_CMD_STATUS=0 seen=()
  _DOT_PROMPT_TEXT="" _DOT_PROMPT_LAST="" _DOT_PROMPT_PWD="" _DOT_PROMPT_ASKED=""
  for event in ${=row}; do one $event; done
  text=$_DOT_PROMPT_TEXT
  [[ $text == full* ]] || text=plain
  one c
  print -r -- "$row"$'\t'"$seen"$'\t'"$text"
done <$VECTORS >$WORK/actual
print done >$WORK/done
exit
EOF
cat >"$WORK/start.zsh" <<'EOF'
zmodload zsh/zpty
zpty -b shell zsh -f -i
zpty -w shell "source ${(q)1}/replay.zsh ${(q)1} ${(q)2} ${(q)3}"
for ((i = 0; i < 600; i++)); do
  [[ ! -e $1/done ]] || break
  while zpty -rt shell chunk 2>/dev/null; do print -rn -- "$chunk"; done
  sleep 0.1
done
EOF
test_start "a_command_gets_the_environment_the_model_gives_it"
zsh -f "$WORK/start.zsh" "$WORK" "$PROOF_VECTORS/prompt.tsv" \
  "$REPO_ROOT/defaults/dot_config/zsh/rc.d/25-async-prompt.zsh" >"$WORK/screen" 2>&1
assert_equals "done" "$(cat "$WORK/done" 2>&1)" "the shell went through every row"
proof_differences prompt "$WORK/actual"

print_summary
