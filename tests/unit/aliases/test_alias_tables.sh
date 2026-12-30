#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # the code in quotes is for the shells under test
# The README of each alias folder is the table that its files are held to, in
# bash and in zsh: every alias is in it with what it expands to, every row is
# an alias, and "Only when `X` is on PATH" is true both ways. Then the two alias
# layers as a user gets them, on a computer with none of the optional programs:
# no alias names one that is not there.
#
# Which standard commands the aliases may hide: test_standard_commands.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/alias-tables.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
BASE="$WORK/base" STUBS="$WORK/stubs" SOME="$WORK/some" HOME_DIR="$WORK/home"
mkdir -p "$BASE" "$STUBS" "$SOME" "$WORK/out" "$HOME_DIR/.dotfiles/scripts/security" "$HOME_DIR/.local/bin"
for dir in Applications Code Desktop Documents Downloads Music Pictures Videos; do mkdir "$HOME_DIR/$dir"; done
: >"$HOME_DIR/.dotfiles/scripts/security/lock-configs.sh"

# What any Linux or macOS has, and what dotfiles needs, whatever else this
# computer has.
STANDARD="awk basename bash cat chgrp chmod chown clear cp crontab cut date df diff dirname du env file find free git grep
gzip head history id kill killall less ln ls make man mkdir more mount mv netstat open ping ps rm rmdir sed sh sleep
sort ss ssh ssh-add ssh-copy-id stat su sudo tail tar tee top touch tr tty umount uname uniq unzip uptime vi wc who whoami xargs xz
bzip2 zip curl python3"
for tool in $STANDARD; do
  real="$(type -P "$tool")" || real=/bin/false
  ln -s "$real" "$BASE/$tool"
done
printf '#!/bin/sh\n' >"$WORK/stub"
chmod +x "${WORK:?}/stub"
ln -s "$WORK/stub" "$HOME_DIR/.local/bin/dot"
ln -s "$WORK/stub" "$BASE/dot"
# A stand-in for each program that a file or a table asks for. SOME has not the
# Python tools, which the aliases replace when they are missing.
for tool in $(cat "$ALIASES"/*/*.aliases.sh "$ALIASES"/*/README.md |
  grep -oE "command -v '?[A-Za-z0-9_.+-]+|\`[A-Za-z0-9_.+-]+\`( and \`[a-z0-9]+\`)? (is|are) on PATH" |
  sed "s/command -v//; s/ on PATH//; s/ is//; s/ are//; s/ and//; s/['\`]//g" | tr ' ' '\n' | sort -u); do
  [[ -e "$BASE/$tool" ]] || ln -s "$WORK/stub" "$STUBS/$tool"
  case "$tool" in black | mypy | ruff | pytest) continue ;; esac
  [[ -e "$BASE/$tool" ]] || ln -s "$WORK/stub" "$SOME/$tool"
done

# dump OUT PATH FILE OSTYPE [NAME=VALUE...]: the aliases after FILE, in $SH.
dump() {
  local out="$1" path="$2" file="$3" ostype="$4"
  shift 4
  env -i "${TRACE_ENV[@]}" HOME="$HOME_DIR" USER=tester TERM=dumb PATH="$path" "$@" "$SH" -c '
    [ -z "${BASH_VERSION:-}" ] || shopt -s expand_aliases
    unalias -a 2>/dev/null
    OSTYPE="$1"
    . "$2" >/dev/null 2>&1
    alias -L 2>/dev/null || alias -p' _ "$ostype" "$file" >>"$out" 2>"$WORK/err"
}

SWITCHES=(DOTFILES_SAFE_ALIASES=1 DOTFILES_ENABLE_SHORT_SUDO=1 DOTFILES_ENABLE_SU_ALIAS=1 DOTFILES_ENABLE_SUDO_ALIAS=1
  DOTFILES_ENABLE_CD_ALIAS=1 DOTFILES_ENABLE_DANGEROUS_ALIASES=1 DOTFILES_LEGACY_EDITOR_ALIASES=1)
# dump_all: what each file defines in $SH, on Linux and macOS, with every
# program and switch and without the switches.
dump_all() {
  local file out editor
  for file in "$ALIASES"/*/*.aliases.sh; do
    out="$WORK/out/$NAME/${file#"$ALIASES"/}"
    mkdir -p "${out%/*}"
    # The shortcuts want the folders that cd-config names. The two loaders
    # read the other files of their folder: they come from one without those.
    case "$file" in
      */cd-shortcuts.aliases.sh)
        printf '. "%s"\n' "${file/shortcuts/config}" "$file" >"$WORK/shortcuts.sh"
        file="$WORK/shortcuts.sh"
        ;;
      */heroku.aliases.sh | */security.aliases.sh)
        mkdir -p "$WORK/alone"
        trace_copy "$file" "$WORK/alone/${file##*/}"
        file="$WORK/alone/${file##*/}"
        ;;
    esac
    dump "$out" "$STUBS:$BASE" "$file" linux-gnu EDITOR=nvim "${SWITCHES[@]}"
    dump "$out" "$SOME:$BASE" "$file" darwin24 EDITOR=nvim
    [[ "$file" == */editor.aliases.sh ]] || continue
    for editor in code emacs subl nano; do
      dump "$out" "$STUBS:$BASE" "$file" linux-gnu EDITOR="$editor" "${SWITCHES[@]}"
    done
  done
}

cat >"$WORK/table.py" <<'EOF'
"""table.py tables ALIASES DUMPS SHELL | guards ALIASES DUMP SHELL | names DUMP"""
import glob
import os
import re
import shlex
import sys

# Rows that only a file of the computer itself, outside HOME, brings in.
OUTSIDE = {"edit_apache_config", "edit_nginx_config"}


def aliases(path):
    """name -> the values it was given, from the output of `alias`."""
    found = {}
    if os.path.exists(path):
        text = open(path, encoding="utf-8").read()
        for statement in re.split(r"^alias (?:-- )?", text, flags=re.M)[1:]:
            name, _, value = shlex.split(statement)[0].partition("=")
            found.setdefault(name, []).append(value)
    return found


def rows(root):
    """(file, name, definition, notes) of every table row about an alias."""
    for readme in sorted(glob.glob(root + "/*/README.md")):
        folder = os.path.dirname(readme)
        files = [os.path.basename(f) for f in glob.glob(folder + "/*.aliases.sh")]
        file, whole = files[0] if len(files) == 1 else "", ""
        for line in open(readme, encoding="utf-8"):
            heading = re.match(r"#+ `(.+\.aliases\.sh)`$", line)
            if heading:
                file, whole = heading[1], ""
            elif re.match(r"\| Variable ", line):
                file = ""
            elif "very definition" in line:
                whole = " " + line.split("very definition")[1].replace("only when", "Only when")
            cells = re.split(r"(?<!\\) \| ", line.strip()[2:-1] if line.startswith("| `") else "")
            if file and len(cells) == 3:
                name = cells[0].strip("`")
                yield (os.path.basename(folder) + "/" + file, name, cells[1], cells[2] + whole)


def matches(value, definition):
    """The first code span of the cell, where <word> stands for what to type."""
    span = re.match(r"`(.+?)`(?=$|[ ,])", definition)
    want = span[1].replace("\\|", "|") if span else ""
    return value.strip() == re.sub(r" <[^>]*>", "", want).strip()


def tables(root, dumps, shell):
    documented = {}
    for file, name, definition, _ in rows(root):
        if "function" not in definition.split("`")[0]:
            documented.setdefault(file, {}).setdefault(name, []).append(definition)
    for path in sorted(glob.glob(root + "/*/*.aliases.sh")):
        file = os.path.relpath(path, root)
        table, found = documented.get(file, {}), aliases(dumps + "/" + file)
        for name, values in found.items():
            for value in set(values):
                if not any(matches(value.replace(HOME, "$HOME"), d) for d in table.get(name, [])):
                    print(f"{file}: {name}={value!r} is not in the table: {table.get(name)}")
        for name in set(table) - set(found) - OUTSIDE:
            if not (name == "history" and shell.startswith("bash")):
                print(f"{file}: {name} is in the table and is no alias")


def guards(root, dump, _):
    """No row that asks for a program is an alias when that is missing."""
    there, asked, free = aliases(dump), {}, set()
    for file, name, _, notes in rows(root):
        needs = re.findall(r"Only when (?:`[\w.+-]+` and )?`([\w.+-]+)` (?:is|are) on PATH(?! or)", notes)
        if [n for n in needs if not os.path.exists(BASE + "/" + n)]:
            asked[name] = file
        else:
            free.add(name)
    for name in sorted(set(asked) & set(there) - free):
        print(f"{asked[name]}: {name}={there[name][0]!r} without its program")


HOME, BASE = os.environ["HOME_DIR"], os.environ["BASE"]
if sys.argv[1] == "names":
    for name, values in aliases(sys.argv[2]).items():
        words = [w for w in values[-1].split() if not re.match(r"\w+=", w) and w[0] != "-" and w not in ("sudo", "command")]
        print(name, words[0].rstrip(";") if words else "sudo")
else:
    {"tables": tables, "guards": guards}[sys.argv[1]](*sys.argv[2:])
EOF
table() { HOME_DIR="$HOME_DIR" BASE="$BASE" python3 -I "$WORK/table.py" "$@" 2>&1; }

# On a computer with the standard programs alone. `deactivate` is a function
# that a Python environment brings with it.
bare_layers() {
  local missing
  dump "$WORK/bare.$NAME" "$BASE" "$WORK/layers.sh" linux-gnu
  test_start "${NAME}_no_alias_names_a_program_that_is_not_there"
  table names "$WORK/bare.$NAME" >"$WORK/names"
  missing="$(env -i HOME="$HOME_DIR" PATH="$BASE" "$SH" -c '. "$1" >/dev/null 2>&1
    while read -r name word; do
      case "$word" in \$* | \"* | deactivate) continue ;; esac
      command -v -- "$word" >/dev/null 2>&1 || echo "$name: $word"
    done <"$2"' _ "$WORK/layers.sh" "$WORK/names")"
  assert_equals "" "$missing" "of $(grep -c . "$WORK/names") aliases"
  test_start "${NAME}_a_condition_in_a_table_holds"
  assert_equals "" "$(table guards "$ALIASES" "$WORK/bare.$NAME" "$NAME")" "without the program there is no alias"
  # `source ~/.bashrc` after an update: a file that returned early the second
  # time ended the layer there, and no alias after it was read.
  test_start "${NAME}_the_layers_can_be_read_twice"
  printf '. "%s"\nunalias -a 2>/dev/null || unalias -m "*"\n. "%s"\n' "$WORK/layers.sh" "$WORK/layers.sh" >"$WORK/twice.sh"
  dump "$WORK/twice.$NAME" "$STUBS:$BASE" "$WORK/twice.sh" linux-gnu
  dump "$WORK/once.$NAME" "$STUBS:$BASE" "$WORK/layers.sh" linux-gnu
  assert_equals "$(sort "$WORK/once.$NAME")" "$(sort "$WORK/twice.$NAME")" "and give the same aliases"
}

render_layers() {
  local layer
  : >"$WORK/chezmoi.toml"
  mkdir "$WORK/render"
  for layer in 90-ux-aliases 91-ux-aliases-lazy; do
    env -i HOME="$WORK/render" PATH="$PATH" "$(type -P chezmoi)" --config "$WORK/chezmoi.toml" \
      --source "$REPO_ROOT/defaults" --persistent-state "$WORK/state.boltdb" execute-template \
      <"$REPO_ROOT/defaults/dot_config/shell/$layer.sh.tmpl" || return 1
  done >"$WORK/layers.sh"
}
RENDERED=1
command -v chezmoi >/dev/null 2>&1 || RENDERED=0
if [[ "$RENDERED" == 1 ]]; then
  test_start "alias_layers_render"
  assert_exit_code 0 "render_layers"
else
  test_skip "chezmoi is not installed: the layers are not rendered"
fi

shells=("$BASH")
! zsh="$(type -P zsh)" || shells+=("$zsh")
for SH in "${shells[@]}"; do
  NAME="${SH##*/}"
  dump_all
  test_start "${NAME}_the_tables_say_what_each_alias_is"
  assert_equals "" "$(table tables "$ALIASES" "$WORK/out/$NAME" "$NAME")" "name by name"
  [[ "$RENDERED" == 0 ]] || bare_layers
done

print_summary
