#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# bin/dot away from its checkout: where it looks for the source tree, what
# it can still do with none or with part of one, and how it names the file
# a broken tree lacks.
#
# Each case is a directory whose bin is a link to the checkout's: `cd ..`
# from there is the case directory, so its other files alone decide what
# the real dispatcher finds. It is started by a relative path, which
# coverage traces resolve against the repository.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-no-source.XXXXXX)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

# new_tree NAME: a case directory in C, holding only bin and an empty home.
new_tree() {
  C="$WORK/$1"
  mkdir -p "$C/home"
  ln -s "$REPO_ROOT/bin" "$C/bin"
}

# data_only DIR: a source tree that has the tables and lacks the libraries,
# as an interrupted checkout leaves it.
data_only() {
  mkdir -p "$1/lib/dot"
  ln -s "$REPO_ROOT/lib/dot/data" "$1/lib/dot/data"
}

# run_dot [VAR=VALUE...] -- ARGS...: dot from the case directory, its output
# in OUT, its errors in ERR and its status in RC.
run_dot() {
  local -a vars=()
  while [[ "$1" != -- ]]; do
    vars+=("$1")
    shift
  done
  shift
  RC=0
  OUT="$(cd "$C" && env -u CHEZMOI_SOURCE_DIR -u XDG_DATA_HOME -u XDG_CACHE_HOME \
    -u XDG_STATE_HOME HOME="$C/home" ${vars[@]+"${vars[@]}"} \
    bash bin/dot "$@" 2>"$WORK/err" </dev/null)" || RC=$?
  ERR="$(cat "$WORK/err")"
}

# source_of: the source tree the last `dot version --json` named.
source_of() { printf '%s' "$OUT" | sed 's/.*"source":"\([^"]*\)".*/\1/'; }

# ── no source at all ────────────────────────────────────────────────────

test_start "no_source_shows_the_usage"
new_tree none
run_dot --
assert_equals "0" "$RC" "dot alone succeeds"
assert_equals "Usage: dot <domain> [object] <verb> [args]" "$OUT" "and prints the usage it knows by itself"
assert_equals "" "$ERR" "with no error"

test_start "no_source_help_and_version"
for topic in help --help -h; do
  run_dot -- "$topic"
  assert_equals "0|Usage: dot <domain> [object] <verb> [args]|" "$RC|$OUT|$ERR" "dot $topic prints the usage"
done
version="$(bash "$REPO_ROOT/bin/dot" --version)"
run_dot -- version
assert_equals "0|" "$RC|$ERR" "dot version succeeds"
assert_contains ".dotfiles ${version#dot }" "$OUT" "with the version"
run_dot -- version --json
assert_equals "0|" "$RC|$(source_of)" "and with --json says there is no source"

test_start "no_source_unknown_words"
run_dot -- nope
assert_equals "127||dot: 'dot nope' is not a command; run 'dot help' [dot.cli.E0001]" "$RC|$OUT|$ERR" "a command is refused with one line"
run_dot -- help nope
assert_equals "64||dot: no help topic or command matches 'nope' [dot.cli.E0005]" "$RC|$OUT|$ERR" "so is a help topic"
run_dot -- version --help
assert_equals "64||dot: no help topic or command matches 'version' [dot.cli.E0005]" "$RC|$OUT|$ERR" "and help there is no table for"

# ── where the source is looked for ──────────────────────────────────────

test_start "source_from_the_environment"
new_tree env
data_only "$C/given"
data_only "$C/home/.dotfiles"
run_dot CHEZMOI_SOURCE_DIR="$C/given" -- version --json
assert_equals "0" "$RC" "version --json succeeds"
assert_equals "$C/given" "$(source_of)" "CHEZMOI_SOURCE_DIR wins over ~/.dotfiles"

test_start "source_missing_from_the_environment"
run_dot CHEZMOI_SOURCE_DIR="$C/absent" -- version --json
assert_equals "$C/home/.dotfiles" "$(source_of)" "a CHEZMOI_SOURCE_DIR that is no directory is passed over"

test_start "source_in_chezmoi_default_directory"
new_tree legacy
data_only "$C/home/.local/share/chezmoi"
run_dot -- version --json
assert_equals "$C/home/.local/share/chezmoi" "$(source_of)" "then chezmoi's own source directory"

test_start "source_in_the_current_directory"
new_tree cwd
data_only "$C"
printf '{\n  "name": "dotfiles"\n}\n' >"$C/package.json"
run_dot -- version --json
assert_equals "$C" "$(source_of)" "last, a current directory that is this package"

test_start "source_through_links"
C="$WORK/links"
mkdir -p "$C/home" "$C/bin" "$C/libexec"
ln -s ../libexec/dot "$C/bin/dot"
ln -s "$REPO_ROOT/bin/dot" "$C/libexec/dot"
run_dot -- version --json
assert_equals "0" "$RC" "a linked dot runs"
assert_equals "$(cd "$REPO_ROOT" && pwd)" "$(source_of)" "a relative then an absolute link lead to the real tree"

# ── a tree without its libraries ────────────────────────────────────────

test_start "version_without_the_ui_library"
new_tree partial
data_only "$C/src"
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- version
version="$(bash "$REPO_ROOT/bin/dot" --version)"
assert_equals "0" "$RC" "dot version succeeds"
assert_contains "Dotfiles Version" "$OUT" "with its heading"
assert_contains ".dotfiles ${version#dot }" "$OUT" "the version"
assert_contains "$C/src" "$OUT" "and the source tree"
assert_not_contains $'\033' "$OUT" "in plain text where there is no terminal"

test_start "help_without_the_help_library"
for topic in "help" "help all" "help --all"; do
  read -r -a words <<<"$topic"
  run_dot CHEZMOI_SOURCE_DIR="$C/src" -- "${words[@]}"
  assert_equals "0 Usage: dot <domain> [object] <verb> [args]" "$RC $OUT" "dot $topic falls back to the usage"
done
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- help --json
assert_equals "$(jq -cS . "$REPO_ROOT/lib/dot/data/commands.json")" "$(jq -cS . <<<"$OUT")" "dot help --json still prints the catalog"

test_start "help_topic_without_the_help_library"
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- help version
assert_equals "0" "$RC" "a topic in the help table is shown"
assert_contains "dot version" "$OUT" "under its name"
assert_contains "Summary" "$OUT" "with its summary"
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- help no-such-topic
assert_equals "64" "$RC" "an unknown topic is a usage error"
assert_equals "dot: no help topic or command matches 'no-such-topic' [dot.cli.E0005]" "$ERR" "that names it, and nothing else"
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- version --help
assert_equals "0|" "$RC|$ERR" "a command's --help is that topic"
assert_contains "Show the installed dotfiles version." "$OUT" "from the help table"
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- nope
assert_equals "127|dot: 'dot nope' is not a command; run 'dot help' [dot.cli.E0001]" "$RC|$ERR" "an unknown command is refused with one line"

test_start "a_missing_module_without_the_ui_library"
run_dot CHEZMOI_SOURCE_DIR="$C/src" -- docs
assert_equals "1" "$RC" "a command whose file is missing fails"
assert_contains "meta.sh not found ($C/src/scripts/dot/commands/meta.sh)" "$ERR" "and is named with its path"

# run_dot_tty ARGS...: dot on a terminal; OUT holds what it shows.
run_dot_tty() {
  printf 'cd %q || exit 1\nexport HOME=%q CHEZMOI_SOURCE_DIR=%q\nunset NO_COLOR\n%q bin/dot %s\n' \
    "$C" "$C/home" "$C/src" "$BASH" "$*" >"$WORK/inner.sh"
  if script --version >/dev/null 2>&1; then
    SHELL="$BASH" script -qec "$BASH '$WORK/inner.sh'" "$WORK/tty" >/dev/null 2>&1 </dev/null
  else
    script -q "$WORK/tty" "$BASH" "$WORK/inner.sh" >/dev/null 2>&1 </dev/null
  fi
  OUT="$(cat "$WORK/tty")"
}

test_start "colours_on_a_terminal_without_the_ui_library"
if command -v script >/dev/null 2>&1; then
  run_dot_tty version
  assert_contains $'\033[32m✓\033[0m Version' "$OUT" "the check mark is green"
  assert_contains $'\033[1mDotfiles Version\033[0m' "$OUT" "the heading is bold, in the terminal's own colour"
else
  echo "  SKIP: script(1) is not installed"
fi

# ── a tree without a command's file ─────────────────────────────────────

test_start "a_missing_command_file_is_named"
new_tree hollow
ln -s "$REPO_ROOT/lib" "$C/lib"
run_dot -- help --readme
assert_equals "1" "$RC" "a missing module fails"
assert_contains "meta.sh not found ($C/scripts/dot/commands/meta.sh)" "$ERR" "and is named with its path"
run_dot -- help --manual
assert_equals "1" "$RC" "so does the manual's"
assert_contains "manual.sh not found" "$ERR" "by name"
run_dot -- doctor
assert_equals "1" "$RC" "and a missing plugin"
assert_contains "dot-doctor not found ($C/plugins/doctor/dot-doctor)" "$ERR" "with its path"

# ── the resolver's own names ────────────────────────────────────────────

test_start "an_entry_route_is_not_a_command"
ln -s "$REPO_ROOT/plugins" "$C/plugins"
for word in @ @x @doctor; do
  run_dot -- "$word"
  assert_equals "127||dot: 'dot $word' is not a command; run 'dot help' [dot.cli.E0001]" "$RC|$OUT|$ERR" "dot $word"
done
new_tree bare
run_dot -- @doctor
assert_equals "127||dot: 'dot @doctor' is not a command; run 'dot help' [dot.cli.E0001]" "$RC|$OUT|$ERR" "nor without the source tree"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
