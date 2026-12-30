#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # the lines below are for the shells under test
# A standard command with standard options behaves as it does without us, or we
# do not take its name. `ls -ltr`, `ps aux` and `hexdump -C` each failed in a
# shell that had our aliases.
#
# The alias and function layers are rendered with chezmoi and loaded in bash,
# zsh and fish, with eza and bat stand-ins that refuse what the real ones
# refuse. Every line of ROWS then runs twice in the same folder, in a plain
# shell and in ours: in a pipe the output and the status are the same, on a
# terminal the status is. A standard name that we take without a row fails, so
# a new alias cannot get in untested.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v zsh >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: zsh and chezmoi are both required"
  echo "RESULTS:0:0:0"
  exit 0
fi

# Every standard tool of a Linux or macOS base system, and what people install
# as if it were one.
STANDARD="ls cat ps top du df find grep egrep fgrep cp mv rm ln mkdir rmdir chmod chown chgrp
diff sort uniq head tail sed awk cut tr wc tee tar gzip gunzip zip unzip less more man date cal kill
killall ssh scp sftp rsync curl wget ping traceroute dig host nslookup su sudo id who w whoami uname
uptime free mount umount file stat touch pwd cd echo printf test expr env xargs time watch patch make
cc gcc ld ar nm od size strip strings join paste comm cmp split fold fmt nl pr tac rev shuf seq yes
sleep basename dirname readlink realpath mktemp install sync dd hexdump xxd base64 md5sum sha1sum
sha256sum shasum cksum sum history alias unalias type which command jobs fg bg wait exit logout exec
eval source set unset export read trap umask ulimit hash hostname ifconfig ip ss netstat lsof nc
crontab at batch nice nohup pgrep pkill reboot halt poweroff shutdown last users groups passwd mail
tty stty reset clear tput script screen tmux ed nano git svn npm node perl ruby bc dc column look
tree openssl gpg docker rename link unlink truncate write wall mesg locate ldd gdb strace cpio
zcat bzip2 xz lp lpr m4 uuidgen open"

# Taken on purpose, and not comparable line by line:
#   logout   leaves a login shell as the builtin does; test_func_logout_platforms
#   history  needs a session's history: see history_in_zsh below
EXEMPT=" logout history "

ROWS='ls -l >/dev/null
ls
ls -t
ls -ltr >/dev/null
ls -tr
ls -lhS >/dev/null
ls -S
ls -la >/dev/null
ls -1a
ls -A
ls -d sub
ls -R
ls old sub
ls -- old
ls missing
cat old
cat -n old
cat -b old
cat -s old
cat -e old
cat old new
cat - <old
cat missing
echo x | cat
du -s sub
du -sk sub
du -a sub
du -h sub
du -s old new sub | sort -n
ps aux | head -1
ps -e | head -1
grep -c a old
grep -n a old new
find . -name old
cp -f old copied; cat copied
cp -r sub copy; ls copy
mv copied moved; ls
rm -f moved
rm -r copy
mkdir made
mkdir sub
mkdir -p deep/er
diff old new
diff -q old new
diff -y old new
ln -s old linked
chmod 644 old
chmod -R u+w sub
hexdump -C old
hexdump -C <old
size --nonsense
last --nonsense
df -k . | head -1
tree --nonsense
date -u +%Y'

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
CHEZMOI_BIN="$(command -v chezmoi)"
SHELL_DIR="$WORK/home/.config/shell"
FISH_DIR="$WORK/home/.config/fish"
mkdir -p "$WORK/render" "$WORK/stubs" "$SHELL_DIR" "$FISH_DIR/conf.d" "${XDG_CACHE_HOME:-$WORK/cache}"
: >"$WORK/chezmoi.toml"

# render TEMPLATE TARGET
render() {
  env -i HOME="$WORK/render" PATH="$PATH" "$CHEZMOI_BIN" --config "$WORK/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --persistent-state "$WORK/state.boltdb" execute-template \
    <"$REPO_ROOT/defaults/dot_config/$1" >"$2"
}

# eza and bat as far as ls and cat differ from them: -t and -S want a value,
# -r is not a value, and bat has no -e.
cat >"$WORK/stubs/eza" <<'STUB'
#!/bin/sh
for a in "$@"; do
  case "$a" in
    -*[!-laA1dRFhTs]*) case "$a" in --*) ;; *) echo "error: invalid value" >&2; exit 2 ;; esac ;;
  esac
  last="$a"
done
case "$last" in missing) exit 2 ;; esac
echo "drawn by eza"
STUB
cat >"$WORK/stubs/bat" <<'STUB'
#!/bin/sh
for a in "$@"; do
  case "$a" in --paging=never | --) ;; -?*) echo "error: unexpected argument" >&2; exit 2 ;; esac
  last="$a"
done
case "$last" in missing) exit 1 ;; esac
echo "drawn by bat"
STUB
chmod +x "${WORK:?}/stubs/eza" "${WORK:?}/stubs/bat"

test_start "the_layers_render"
rc=0
for layer in 90-ux-aliases 91-ux-aliases-lazy 50-logic-functions; do
  render "shell/$layer.sh.tmpl" "$SHELL_DIR/$layer.sh" || rc=$?
done
for conf in aliases functions; do
  render "fish/conf.d/$conf.fish.tmpl" "$FISH_DIR/conf.d/$conf.fish" || rc=$?
done
cp -R "$REPO_ROOT/defaults/dot_config/fish/functions" "$FISH_DIR/functions" || rc=$?
assert_equals "0" "$rc" "aliases and functions render"

# The folder each line starts from: an old large file and a new small one.
mkdir -p "$WORK/template/sub"
printf 'a\n\n\nlarge file\n' >"$WORK/template/old"
printf 'a\nb\n' >"$WORK/template/new"
printf 'x\n' >"$WORK/template/sub/.hidden"
touch -t 202001010000 "$WORK/template/old"
printf '%s\n' "$ROWS" >"$WORK/rows"

# What runs the rows, each in a fresh copy of the folder. $OUT/N holds what
# line N printed (in a pipe) and $OUT/N.status its status.
cat >"$WORK/run.sh" <<'RUN'
if [ "$MODE" = ours ]; then
  . "$LAYERS/50-logic-functions.sh"
  . "$LAYERS/90-ux-aliases.sh"
  . "$LAYERS/91-ux-aliases-lazy.sh"
fi
n=0
while IFS= read -r line <&3; do
  n=$((n + 1))
  command rm -rf "${WORK:?}/files"
  command cp -Rp "$WORK/template" "$WORK/files"
  cd "$WORK/files" || exit 1
  if [ "$WHERE" = pipe ]; then
    (eval "$line") </dev/null 2>/dev/null >"$OUT/$n"
  else
    (eval "$line") </dev/null 3<&-
  fi
  echo "$?" >"$OUT/$n.status"
done 3<"$WORK/rows"
RUN
# An abbreviation expands when it is typed, so the first word is looked up.
cat >"$WORK/run.fish" <<'RUN'
function expanded
    set -l words (string split -m1 ' ' -- $argv[1])
    if test "$MODE" = ours; and abbr -q $words[1]
        set -l found (abbr --show | string match -r "^abbr -a -- $words[1] (.*)")
        set words[1] (string unescape -- $found[2])
    end
    string join ' ' $words
end
set n 0
for line in (command cat $WORK/rows)
    set n (math $n + 1)
    command rm -rf $WORK/files
    command cp -Rp $WORK/template $WORK/files
    cd $WORK/files
    if test $WHERE = pipe
        eval (expanded $line) </dev/null 2>/dev/null >$OUT/$n
    else
        eval (expanded $line) </dev/null
    end
    echo $status >$OUT/$n.status
end
RUN

# in_shell SHELL MODE FILE [RUNNER...]: run FILE in SHELL with (ours) or
# without (plain) our layers, and with none of the caller's settings.
in_shell() {
  local shell="$1" mode="$2" file="$3"
  local -a cmd=()
  shift 3
  case "$shell-$mode" in
    bash-*) cmd=("${BASH:-bash}" --norc --noprofile -O expand_aliases "$file.sh") ;;
    zsh-*) cmd=(zsh -f "$file.sh") ;;
    fish-ours) cmd=(fish -i "$file.fish") ;;
    fish-*) cmd=(fish --no-config "$file.fish") ;;
  esac
  env -i HOME="$WORK/home" USER="$(id -un)" TERM=xterm-256color LC_ALL=C TMPDIR="$WORK" \
    PATH="$WORK/stubs:$PATH" WORK="$WORK" LAYERS="$SHELL_DIR" MODE="$mode" \
    WHERE="${WHERE:-pipe}" OUT="$WORK/out.$mode" NAMES="${STANDARD//$'\n'/ }" "$@" "${cmd[@]}"
}

# different SHELL WHERE: the lines whose outcome is not that of a plain shell.
# same_status WHERE N: a Mac's ls fails with 1 and eza, which takes its place at
# a terminal, with 2: there, that both fail is enough.
same_status() {
  cmp -s "$WORK/out.plain/$2.status" "$WORK/out.ours/$2.status" && return
  [[ "$(uname -s):$1" == Darwin:terminal ]] && ! grep -qx 0 "$WORK/out.plain/$2.status" "$WORK/out.ours/$2.status"
}
different() {
  local mode n=0 line
  for mode in plain ours; do
    rm -rf "${WORK:?}/out.$mode"
    mkdir -p "$WORK/out.$mode"
    if [[ "$2" == pipe ]]; then
      WHERE=pipe in_shell "$1" "$mode" "$WORK/run" >/dev/null 2>&1 </dev/null
    else
      WHERE=terminal in_shell "$1" "$mode" "$WORK/run" \
        python3 "$REPO_ROOT/tests/framework/pty_run.py" --timeout 60 -- >/dev/null 2>&1 </dev/null
    fi
  done
  while IFS= read -r line; do
    n=$((n + 1))
    same_status "$2" "$n" &&
      { [[ "$2" != pipe ]] || cmp -s "$WORK/out.plain/$n" "$WORK/out.ours/$n"; } ||
      printf '%s\n' "$line"
  done <"$WORK/rows"
}

# The standard names that our layers define.
cat >"$WORK/names.sh" <<'RUN'
. "$LAYERS/50-logic-functions.sh"
. "$LAYERS/90-ux-aliases.sh"
. "$LAYERS/91-ux-aliases-lazy.sh"
for n in $(echo "$NAMES"); do
  if alias "$n" || typeset -f "$n"; then echo "taken $n"; fi
done
RUN
cat >"$WORK/names.fish" <<'RUN'
for n in (string split -n ' ' -- $NAMES)
    if abbr -q $n; or test -e ~/.config/fish/functions/$n.fish; or functions $n 2>/dev/null | string match -q "*'Dotfiles: $n'*"
        echo "taken $n"
    end
end
RUN

shells="bash zsh"
command -v fish >/dev/null 2>&1 && shells="$shells fish"

for sh in $shells; do
  test_start "standard_names_taken_in_$sh"
  names="$(in_shell "$sh" ours "$WORK/names" 2>/dev/null </dev/null | sed -n 's/^taken //p')"
  assert_contains "ls" "$names" "the layers loaded"
  untested=""
  for name in $names; do
    [[ "$EXEMPT" == *" $name "* ]] || grep -qE "(^|[|;] )$name( |\$)" <<<"$ROWS" || untested+=" $name"
  done
  assert_equals "" "$untested" "each standard name we take has a line here"

  test_start "standard_options_in_$sh"
  assert_equals "" "$(different "$sh" pipe)" "in a pipe: the output and status of a plain shell"

  test_start "standard_options_on_a_terminal_in_$sh"
  assert_equals "" "$(different "$sh" terminal)" "on a terminal: the status of a plain shell"
done

# zsh numbers what `history` lists, and takes a range: with one, only that
# range; ours adds the date of each entry.
cat >"$WORK/history.sh" <<'RUN'
[ "$MODE" = plain ] || . "$LAYERS/90-ux-aliases.sh"
HISTSIZE=100
for c in one two three four five; do print -s "$c"; done
for line in "history -3" "history 4" "history 2 3" "history -n -2" "history -r -3"; do
  echo "$line:" $(eval "$line" | command awk '{print $NF}')
done
RUN
test_start "history_in_zsh"
assert_equals "$(in_shell zsh plain "$WORK/history" 2>&1)" "$(in_shell zsh ours "$WORK/history" 2>&1)" \
  "history with a number or a range lists the same entries"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
