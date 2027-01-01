#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# Home, End and Delete move and delete in zsh, with vi's keys and with emacs'.
#
# A terminal sends each as a code that begins with Escape. zsh binds none of
# them, so that in vi mode Home left the insert mode and the letters after it
# were commands. The keys are pressed on a real terminal here.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v zsh >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: zsh or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

W="$(mktemp -d)"
trap 'rm -rf "${W:?}"' EXIT
mkdir -p "$W/home" "$W/zdot" "$W/pick"
touch "$W/pick/pick1" "$W/pick/pick2" "$W/pick/pick3"

# render <profile>: the options of zsh with that profile.
render() {
  printf '[data]\nprofile = "%s"\n' "$1" >"$W/chezmoi.toml"
  env -i HOME="$W/home" PATH="$PATH" chezmoi --config "$W/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$W/state.boltdb" \
    execute-template <"$REPO_ROOT/defaults/dot_config/zsh/rc.d/30-options.zsh.tmpl" >"$W/$1.zsh"
}

cat >"$W/press.py" <<'PY'
"""Type keys into an interactive zsh and press Enter."""
import os, pty, select, sys, time

zsh, home = sys.argv[1], sys.argv[2]
keys = sys.argv[3].encode().decode("unicode_escape").encode()
pid, fd = pty.fork()
if pid == 0:
    env = {"HOME": home, "ZDOTDIR": home, "TERM": "xterm", "PATH": "/usr/bin:/bin"}
    os.execve(zsh, [zsh, "-d", "-i"], env)


def until(mark, seconds):
    seen, end = b"", time.time() + seconds
    while mark not in seen and time.time() < end:
        if select.select([fd], [], [], 0.1)[0]:
            try:
                seen += os.read(fd, 4096)
            except OSError:
                break


until(b"READY>", 20)
# Each key by itself: a terminal sends its code in one piece.
for part in keys.split(b"|"):
    os.write(fd, part)
    time.sleep(0.15)
os.write(fd, b"\r")
until(b"HEARD", 5)
os.close(fd)
PY

# line <profile> <mode> <keys>: what zsh was given to run. The keys are
# separated by "|".
line() {
  rm -f "$W/ran"
  cat >"$W/zdot/.zshrc" <<RC
_dotfiles_add_precmd() { :; }; _dotfiles_add_preexec() { :; }
source "$W/$1.zsh"
$2
KEYTIMEOUT=5
PS1='READY>'
zshaddhistory() { print -rn -- "\${1%%\$'\n'}" >"$W/ran"; print HEARD; return 1; }
RC
  python3 "$W/press.py" "$(command -v zsh)" "$W/zdot" "$3" >/dev/null 2>&1
  cat "$W/ran" 2>/dev/null
}

test_start "the_options_render"
rc=0
{ render laptop && render beonux; } || rc=$?
assert_equals "0" "$rc" "with vi's keys, and with the profile that leaves them alone"

for how in "laptop|" "laptop|bindkey -e" "beonux|bindkey -e" "beonux|bindkey -v"; do
  profile="${how%%|*}" mode="${how#*|}"
  name="${profile}_${mode#bindkey -}"
  test_start "home_and_end_$name"
  assert_equals ": abc" "$(line "$profile" "$mode" 'ab|\x1b[H|: |\x1b[F|c')" "Home goes to the start, End to the end"
  test_start "home_and_end_of_other_terminals_$name"
  assert_equals ": abc" "$(line "$profile" "$mode" 'ab|\x1bOH|: |\x1bOF|c')" "the codes that some terminals send"
  test_start "shift_tab_$name"
  assert_equals ": pick1x" "$(line "$profile" "$mode; cd '$W/pick'; setopt menu_complete" ': p|\t|\t|\x1b[Z|x')" "back to the completion before, and typing goes on"
  test_start "delete_$name"
  assert_equals ": b" "$(line "$profile" "$mode" 'x: b|\x1b[H|\x1b[3~')" "Delete takes the letter under the cursor"
done

test_start "a_key_that_is_bound_keeps_what_it_does"
kept="$(env -i HOME="$W/zdot" PATH=/usr/bin:/bin TERM=dumb "$(command -v zsh)" -f -i -c '
  _dotfiles_add_precmd() { :; }; _dotfiles_add_preexec() { :; }
  bindkey -M emacs "^[[H" kill-whole-line; bindkey -M viins "^[[3~" kill-word
  source "$1"
  bindkey -M emacs "^[[H"; bindkey -M viins "^[[3~"; bindkey -M viins "^[[H"' _ "$W/beonux.zsh" 2>/dev/null)"
assert_equals '"^[[H" kill-whole-line
"^[[3~" kill-word
"^[[H" beginning-of-line' "$kept" "only the free keys are bound"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
