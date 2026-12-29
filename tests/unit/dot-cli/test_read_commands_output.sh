#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What every read command prints, by the kind of place it prints to:
#   a terminal          the banner names the command that was asked for, and
#                       every row has its symbol in colour, in one column
#   a file, TERM=dumb   not one escape code
#   DOTFILES_ACCESSIBILITY=1   ASCII only, as lib/dot/ui.sh promises
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"
# shellcheck source=../../framework/cli_sandbox.sh
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
# shellcheck source=../../framework/read_commands.sh
source "$SCRIPT_DIR/../../framework/read_commands.sh"

read_commands_stubs
sandbox_stub mise <<'EOF'
[ "$*" != "ls --json" ] || echo '{"jq": [{"version": "1.7", "source": {"path": "'"$HOME"'/mise.toml"}}]}'
EOF
# shellcheck disable=SC2034 # read_commands.sh reads them
{
  PTY=("$(command -v python3)" "$REPO_ROOT/tests/framework/pty_run.py" --cols 200 --)
  READ_RUNNER=("${PTY[@]}")
  SANDBOX_ENV=(LANG=C.UTF-8)
  read_commands_run terminal
  SANDBOX_ENV=(LANG=C.UTF-8 TERM=dumb)
  read_commands_run dumb
  SANDBOX_ENV=(LANG=C.UTF-8 DOTFILES_ACCESSIBILITY=1)
  read_commands_run accessible
  READ_RUNNER=() SANDBOX_ENV=(LANG=C.UTF-8)
  read_commands_run file
}

# check RULE FOLDER: the commands in $WORK/FOLDER that break RULE, one a line
# with what breaks it.
check() {
  python3 - "$1" "$WORK/$2" "$REPO_ROOT/lib/dot/data/commands.json" <<'PY'
import json, pathlib, re, sys

rule, folder, table = sys.argv[1], pathlib.Path(sys.argv[2]), json.load(open(sys.argv[3]))
summaries = {c["spelling"]: c["summary"] for d in table["domains"] for c in d["commands"]}
SGR = re.compile(r"\x1b\[[0-9;]*m")
ROW = re.compile(r"^  (?:\x1b\[[0-9;]*m)*([✓✗⚠•])")


def banner(name, text):
    plain = SGR.sub("", text)
    said = re.search(r"^  Command +dot (.*?)\s*$", plain, re.M)
    summary = re.search(r"^  Summary +(.*?)\s*$", plain, re.M)
    if said and said[1] != name:
        yield f"says it is 'dot {said[1]}'"
    elif said and (not summary or summary[1] != summaries[name]):
        yield f"summary: {summary and summary[1]}"


def rows(name, text):
    for line in text.split("\n"):
        if ROW.match(line) and not re.match(r"^  \x1b\[[0-9;]*m[✓✗⚠•]\x1b\[0m \S", line):
            yield repr(line[:60])


def escapes(name, text):
    for line in text.split("\n"):
        if "\x1b" in line:
            yield repr(line[:80])


# A fixed colour, one of the 256 or an RGB one, reads on a dark background or
# on a light one, not on both; the first sixteen follow the terminal's theme.
def fixed_colours(name, text):
    for line in text.split("\n"):
        if re.search(r"\x1b\[[0-9;]*[34]8;[25];", line):
            yield repr(line[:80])


def ascii_only(name, text):
    for line in text.split("\n"):
        if not line.isascii():
            yield repr(line[:80])


# Nothing to show is said: a heading or a table head is not the last line.
# Silent by contract: a diff without differences, a hook that allows the
# call, a table made of the empty input.
SILENT = {"config diff", "cli hook check", "ui table show"}


def silent(name, text):
    lines = [line for line in SGR.sub("", text).split("\n") if line.strip()]
    if name not in SILENT and (not lines or re.match(r"^(--- .* ---|== .* ==|\s*─+)$", lines[-1].rstrip())):
        yield f"ends with {lines[-1:]}"


def nulls(name, text):
    for line in text.split("\n"):
        if re.search(r"(?<!/)\bnull\b", line) and not re.search(r"[{\[\":,] *null", line):
            yield repr(line[:80])


for path in sorted(folder.glob("*.rc")):
    name = path.name[:-3]
    text = "".join(p.read_text(errors="replace") for p in (path.with_suffix(""), path.with_suffix(".err")) if p.exists())
    for fault in list({"banner": banner, "rows": rows, "escapes": escapes, "fixed": fixed_colours, "ascii": ascii_only, "silent": silent, "nulls": nulls}[rule](name, text))[:2]:
        print(f"dot {name}: {fault}")
PY
}

test_start "read_commands_ran"
assert_equals "$(read_commands | wc -l | tr -d ' ')" "$(find "$WORK/terminal" -name '*.rc' | wc -l | tr -d ' ')" "each read command"
assert_contains "Command" "$(cat "$WORK/terminal/config check")" "banners are shown on a terminal"

test_start "banner_names_the_command"
assert_equals "" "$(check banner terminal)" "as it was typed, with its own summary"

test_start "rows_line_up"
assert_equals "" "$(check rows terminal)" "a coloured symbol, one space, the label"

test_start "colours_follow_the_terminal"
assert_equals "" "$(check fixed terminal)" "none is fixed, so all read on a light background too"

test_start "no_escape_codes_in_a_file"
assert_equals "" "$(check escapes file)" "nothing but text"

test_start "no_escape_codes_on_a_dumb_terminal"
assert_equals "" "$(check escapes dumb)" "nothing but text"

test_start "accessible_mode_is_ascii"
assert_equals "" "$(check ascii accessible)" "no symbol a screen reader spells out"

test_start "nothing_to_show_is_said"
assert_equals "" "$(check silent file)" "never only a heading, or no word at all"

test_start "no_null_is_shown"
assert_equals "" "$(check nulls file)" "a missing value is left out or named"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
