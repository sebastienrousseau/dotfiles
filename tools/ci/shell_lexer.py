# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Quotes and groupings of a shell script, followed from line to line.

`ShellLexer` is what tools/ci/shell_trace_lines.py uses to tell where a
statement ends. It is no parser: it knows the quotes, substitutions,
groupings, `[[ ]]` tests and here-documents that can leave a line open.
"""
import re
from dataclasses import dataclass, field
from typing import ClassVar

heredoc_re = re.compile(
    r"""<<(-?)\s*(?:"([^"]*)"|'([^']*)'|\\?([A-Za-z_][A-Za-z0-9_.\-]*))"""
)
# `[[` opens a test only where a command can start.
cond_head_re = re.compile(
    r"(^|[;&|({!)]|\b(if|elif|while|until|then|do|else|time))\s*$"
)
WORDISH = ("word", "arith", "btick", "cond", "param")


@dataclass
class LineScan:
    """What one physical line holds, beyond the state it leaves open."""

    heredocs: list = field(default_factory=list)  # (terminator, strip tabs)
    has_subst: bool = False
    unmatched_close: int = 0
    ends_with_backslash: bool = False


def starts_comment(line, i):
    """True when the unquoted `#` at `i` opens a comment."""
    return i == 0 or line[i - 1] in " \t;&|("


class ShellLexer:
    """Shell lexer state, advanced one physical line at a time.

    `quote` (None / `'` / `"`) and `stack` (open word-level or
    command-level groupings, each with the quote to restore when it
    closes) carry across lines, which is what tells us whether the next
    physical line continues this statement.
    """

    def __init__(self):
        self.quote = None
        self.stack = []
        self.seen = LineScan()

    def scan(self, line):
        """Advance across `line` and return its LineScan."""
        self.seen = LineScan()
        i = 0
        while i < len(line):
            i = self._step(line, i)
        return self.seen

    def inside_word(self):
        """True while a quote or a word-level grouping is still open."""
        return bool(self.quote) or any(k in WORDISH for k, _ in self.stack)

    # Each method below consumes what starts at `i`, returning the index after.

    def _step(self, line, i):
        c = line[i]
        if self.quote == "'":
            if c == "'":
                self.quote = None
            return i + 1
        if c == "\\":
            # A trailing backslash continues the line everywhere except
            # inside single quotes (handled above).
            self.seen.ends_with_backslash = i + 1 >= len(line)
            return i + 2
        if self.quote == '"':
            return self._in_double_quotes(line, i)
        if self.stack and self.stack[-1][0] == "param":
            return self._in_parameter(line, i)
        if c == "#" and starts_comment(line, i):
            return len(line)
        consume = self._UNQUOTED.get(c)
        return consume(self, line, i) if consume else i + 1

    def _in_double_quotes(self, line, i):
        """`$(`, `$((` and backticks re-open command context inside a
        double-quoted word."""
        c = line[i]
        if c == '"':
            self.quote = None
        elif c == "$":
            return self._dollar(line, i)
        elif c == "`":
            self._open("btick", has_subst=True)
        return i + 1

    def _in_parameter(self, line, i):
        """`${name:-word}`: a `"` in it is not the end of the quotes around it."""
        c = line[i]
        if c == "}":
            self.quote = self.stack.pop()[1]
        elif c in "\"'":
            self.quote = c
        elif c == "$":
            return self._dollar(line, i)
        elif c == "`":
            self._open("btick", has_subst=True)
        return i + 1

    def _open(self, kind, has_subst=False):
        """Open a grouping; the quote around it is back when it closes."""
        self.stack.append((kind, self.quote))
        self.quote = None
        self.seen.has_subst = self.seen.has_subst or has_subst

    def _open_quote(self, line, i):
        self.quote = line[i]
        return i + 1

    def _backtick(self, _line, i):
        if self.stack and self.stack[-1][0] == "btick":
            self.quote = self.stack.pop()[1]
        else:
            self._open("btick", has_subst=True)
        return i + 1

    def _dollar(self, line, i):
        if line.startswith("$((", i):
            self._open("arith")
            return i + 3
        if line.startswith("$(", i):
            self._open("word", has_subst=True)
            return i + 2
        if line.startswith("${", i):
            self._open("param")
            return i + 2
        return i + 1

    def _less_than(self, line, i):
        # `<<<` is a here-string, not a here-document: consume it whole so
        # its word is never mistaken for a here-doc terminator.
        if line.startswith("<<<", i):
            return i + 3
        # `<<` opens a here-document, but `1 << 2` inside `$(( ))` is a
        # left shift — the arith guard keeps the two apart.
        if line.startswith("<<", i) and not any(k == "arith" for k, _ in self.stack):
            return self._heredoc(line, i)
        return self._process_subst(line, i)

    def _heredoc(self, line, i):
        m = heredoc_re.match(line, i)
        if not m:
            return i + 2
        self.seen.heredocs.append((m.group(2) or m.group(3) or m.group(4),
                                   m.group(1) == "-"))
        return m.end()

    def _process_subst(self, line, i):
        if not line.startswith("(", i + 1):
            return i + 1
        self._open("word", has_subst=True)
        return i + 2

    def _equals(self, line, i):
        if not line.startswith("(", i + 1):
            return i + 1
        self._open("word")  # `name=(` / `name+=(` array
        return i + 2

    def _open_paren(self, line, i):
        if line.startswith("((", i):
            self._open("arith")
            return i + 2
        self._open("cmd")  # subshell group
        return i + 1

    def _open_bracket(self, line, i):
        """`[[`, whose lines bash reports as one."""
        if line[i:i + 3].rstrip() == "[[" and cond_head_re.search(line[:i]):
            self._open("cond")
            return i + 2
        return i + 1

    def _close_bracket(self, line, i):
        """`]]`, and any paren a pattern such as `^[(]$` left open."""
        kinds = [k for k, _ in self.stack]
        if "cond" not in kinds or not re.search(r"(^|\s)\]\]", line[max(i - 1, 0):i + 2]):
            return i + 1
        while self.stack.pop()[0] != "cond":
            pass
        return i + 2

    def _close_paren(self, line, i):
        if not self.stack:
            self.seen.unmatched_close += 1
            return i + 1
        if self.stack[-1][0] == "cond":  # in a pattern such as `^[)]$`
            return i + 1
        kind, self.quote = self.stack.pop()
        return i + 2 if kind == "arith" and line.startswith("))", i) else i + 1

    _UNQUOTED: ClassVar = {
        "'": _open_quote,
        '"': _open_quote,
        "`": _backtick,
        "$": _dollar,
        "<": _less_than,
        ">": _process_subst,
        "=": _equals,
        "(": _open_paren,
        ")": _close_paren,
        "[": _open_bracket,
        "]": _close_bracket,
    }
