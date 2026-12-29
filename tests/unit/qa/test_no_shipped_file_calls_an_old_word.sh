#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test-kind: structural
# Regression for: nineteen of our own examples, the published MCP card and
# `dot help docs` named commands that had ended in 0.2.538, and the cockpit
# started `dot ai chat` and `dot ai serve`, which end in 0.2.582. Nothing we
# ship may call or show a command that has ended or is about to: such a call
# works today and fails for the user after the next update.
# The old names are the alias records of the command table.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/old-words.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
cat >"$WORK/old_words.py" <<'PY'
"""old_words.py TABLE FILE...: print FILE:LINE: COMMAND for each old command
that a line calls or shows. Comments are left out, and lines that say that a
command has ended."""
import re
import sys

OLD = [r[1] for r in (line.split("|") for line in open(sys.argv[1], encoding="utf-8"))
       if r[0] == "alias" and r[2] in ("deprecated", "removed")]
NAMES = "|".join(re.escape(n) for n in sorted(OLD, key=len, reverse=True))
# Not `dot sandbox: ...`, the start of a message, and not `dot new/`.
CALL = re.compile(rf"(?<![\w./-])dot ({NAMES})(?![\w:/-])")
COMMENT = re.compile(r"(^|\s)(#|//|--)\s.*")
ENDED = re.compile(r"\bexits 127\b|\b(was|were) removed\b|not a `dot` command|\bold name\b")
OTHER = re.compile(r"\b(Join|Path)\(|^\s*local ")  # a folder; names of variables
SPELLINGS = [
    (re.compile(r'dotExec\("'), "dot ai "),  # the cockpit's way to run dot ai
    (re.compile(r'"?\$\{?(dot|DOT|DOT_CLI)\}?"?(?=\s)|"?[\w$/{}.-]*bin/dot"?(?=\s)'), "dot"),
    (re.compile(r"""["'],\s*["']"""), " "),  # "dot", "ai", "chat"
]


def called(line, page):
    """The old commands in one line."""
    if ENDED.search(line) or OTHER.search(line):
        return []
    if not page:
        line = COMMENT.sub("", line)
    for pattern, plain in SPELLINGS:
        line = pattern.sub(plain, line)
    return CALL.findall(line)


for name in sys.argv[2:]:
    try:
        with open(name, encoding="utf-8") as file:
            lines = file.read().split("\n")
    except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
        continue
    for number, line in enumerate(lines, 1):
        for word in called(line, name.endswith(".md")):
            print(f"{name}:{number}: dot {word}")
PY

test_start "every_way_to_call_an_old_word_is_seen"
cat >"$WORK/calls" <<'TXT'
dot env emit
bash "$dot" secrets list
"$REPO_ROOT/bin/dot" ai chat claude
exec.Command("dot", "ai", "serve")
return m, dotExec("chat", t.name)
"note": "`dot mode set` is not exposed"
TXT
assert_equals "1 2 3 4 5 6" \
  "$(python3 "$WORK/old_words.py" "$REPO_ROOT/lib/dot/data/commands.txt" "$WORK/calls" | cut -d: -f2 | paste -sd' ' -)" "each line is found"

test_start "a_line_that_calls_none_is_left_alone"
cat >"$WORK/calls" <<'TXT'
dot ai start claude
x=1 # `dot env load` was the old spelling
printf 'dot sandbox: %s\n' "$1"
  local file dot new before
filepath.Join(state, "dot", "ai", "serve")
`dot cl` was removed in 0.2.538
dot system update
TXT
assert_equals "" "$(python3 "$WORK/old_words.py" "$REPO_ROOT/lib/dot/data/commands.txt" "$WORK/calls")" "no false alarm"

test_start "nothing_we_ship_calls_an_old_word"
cd "$REPO_ROOT" || exit 1
files=()
while IFS= read -r file; do
  case "$file" in
    # The table, its manifests and the pages made from it list the old names.
    lib/dot/data/commands.* | plugins/*/commands.txt | plugins/*/dot-plugin.toml | docs/manual/command-index.md) ;;
    *) files+=("$file") ;;
  esac
done < <(git ls-files .well-known bin defaults docs/manual examples install install.sh lib plugins scripts share templates README.md)
assert_true "[[ ${#files[@]} -gt 500 ]]" "the shipped files are listed"
assert_equals "" "$(python3 "$WORK/old_words.py" lib/dot/data/commands.txt "${files[@]}")" "each call has a spelling that stays"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
