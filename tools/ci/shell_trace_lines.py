# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Which physical lines of a shell script `set -x` can report.

`analyze(path)` is what tools/ci/coverage_aggregate.py builds the lcov
denominator from. `ShellLexer` follows quotes and groupings from line to
line; `LineClassifier` turns what it sees into measured, folded and
skipped lines.
"""
import re
from dataclasses import dataclass, field
from typing import ClassVar

# -----------------------------------------------------------------------------
# Source analysis — which physical lines can bash xtrace ever report, and
# which physical line does it report a multi-line statement on?
#
# `set -x` does NOT emit a record for every line that runs. Several
# constructs execute perfectly well and never produce a `+@COV@:` record at
# their own line number, so counting them as "executable" put permanently
# unhittable lines in the denominator and capped per-file coverage well
# below 100%. Every exclusion below was established by running a fixture
# under this runner's own PS4 + `set -x` and observing that no record
# appears for the line; the fixtures live in
# tests/unit/ci/test_run_coverage_aggregator.sh and are asserted on every
# run so this classifier cannot silently drift.
#
# Observed (bash 5.3, and the same on 5.2):
#
#   1. Function-definition headers. `greet() {`, `greet()` + `{` on the
#      next line, and `function greet {` all emit nothing; only the body
#      is traced. A one-line definition (`f() { echo hi; }`) IS traced,
#      because the body is on that line — so it stays in the denominator.
#
#   2. `case` pattern labels. `a | x)`, `"hello world")`, `'')` and `*)`
#      emit nothing even when the arm matches; the arm's body is what
#      gets traced. The old `case_pattern` regex only recognised bare
#      `foo)`, so every label with alternation, quoting or a space was
#      still counted. A label with its body on the same line
#      (`x) echo x ;;`) IS traced and stays.
#
#   3. Interior lines of a multi-line *word*: an unterminated `$( )`,
#      `<( )`, `>( )`, backtick, `name=( )` array assignment, `$(( ))`,
#      or an unterminated quoted string. Nothing inside is ever reported
#      at its own line; bash attributes the whole statement to ONE
#      physical line of the construct — sometimes the first, sometimes
#      the last:
#
#        a=$(          -> record lands on the closing `)` line
#          echo A
#        )
#        echo "$(      -> record lands on the `echo` line
#          echo B
#        )"
#
#      Guessing which end would risk dropping a genuinely covered line,
#      so instead the statement is *folded*: the first physical line is
#      the single denominator entry, and a record on any later physical
#      line of the same statement counts as a hit on it (`alias` below).
#      That is exact — one logical statement, one denominator slot, hit
#      iff bash traced it anywhere — and needs no guess.
#
#   4. Backslash-continuation lines that carry only more words of the
#      same command (`printf '%s' \` / `"one" \` / `"two"`): only the
#      first line is traced. But a continuation that STARTS a new
#      command is traced at its own line (`true && \` / `  echo x`, or
#      `cmd \` / `  || echo fallback`), so those are kept. The
#      discriminator is an operator at the head of the continuation or
#      at the tail of the line before it.
#
#   5. Compound terminators carrying only a redirection: `done <"$f"`,
#      `fi >/dev/null`, `} >/dev/null` emit nothing — the redirection is
#      set up by the compound command, which was already traced at its
#      head. `done | cat` IS traced (the pipeline's next element runs
#      there), so it stays. `done < <(cmd)` is traced there only outside
#      a function: inside one, bash reports `cmd` at the function's first
#      line, so no test could ever cover the line.
#
# Deliberately NOT excluded — see the report in #883 for the evidence:
#   * `(` / `)` of a bare subshell group and `{` / `}` of a brace group:
#     already dropped by the structural rule, and the statements INSIDE
#     such a group are traced at their own lines, so they stay.
#   * Lines that are merely untested (an `if` branch never taken, a
#     function never called). Those are the thing coverage is for.
#   * `x) ;;` — a case label with an empty body on the same line emits
#     nothing, but the shape is indistinguishable from `x) cmd ;;`
#     without a real parser. Left in the denominator; it understates.
# -----------------------------------------------------------------------------
heredoc_re = re.compile(
    r"""<<(-?)\s*(?:"([^"]*)"|'([^']*)'|\\?([A-Za-z_][A-Za-z0-9_.\-]*))"""
)
excl_line_re = re.compile(r"#\s*LCOV_EXCL_LINE")
excl_start_re = re.compile(r"#\s*LCOV_EXCL_START")
excl_stop_re = re.compile(r"#\s*LCOV_EXCL_STOP")
# Scripts that explicitly turn off xtrace can't be measured by this
# mechanism — the bash runtime simply stops emitting trace records.
# Treat everything after `set +x` / `set +o xtrace` as excluded so it
# doesn't sink the denominator.
xtrace_off_re = re.compile(r"^\s*set\s+(\+x|\+o\s+xtrace)\b")
structural_re = re.compile(
    r"^\s*("
    r"fi|done|else|elif|esac|then|do|in|"
    r"done\s+<\s*<\(.*\)|"  # see 5 above
    r"\}|\{|\(|"
    r"\)\s*;?;?\s*$|"  # bare `)` (subshell / case-pattern close)
    r";;&?\s*$|"       # `;;` / `;;&` case-clause terminators
    r";&\s*$"          # `;&` fallthrough terminator
    r")\s*(#.*)?$"
)
func_hdr_re = re.compile(
    r"^\s*(function\s+)?[A-Za-z_][A-Za-z0-9_:.+\-]*\s*\(\s*\)\s*(\{\s*)?(#.*)?$"
)
func_hdr_kw_re = re.compile(
    r"^\s*function\s+[A-Za-z_][A-Za-z0-9_:.+\-]*\s*(\{\s*)?(#.*)?$"
)
case_open_re = re.compile(r"^\s*case\b")
esac_re = re.compile(r"^\s*esac\b")
terminator_redir_re = re.compile(
    r"^\s*(done|fi|esac|\}|\))\s+(?P<rest>[0-9]*[<>].*)$"
)
cont_op_head_re = re.compile(r"^\s*(\|\||&&|\||;;?|&)")
# A backslash-continued command whose continuation begins with `&&` or
# `||` is attributed to the OPERATOR line, not its own, on bash 5.2 —
# and to its own line on 5.3. See _is_reported_elsewhere().
cont_andor_re = re.compile(r"^\s*(&&|\|\|)")
cont_op_tail_re = re.compile(
    r"(\|\||&&|\||;|&|\(|\{|!|\bthen\b|\bdo\b|\belse\b)\s*$"
)
WORDISH = ("word", "arith", "btick")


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

    def _close_paren(self, line, i):
        if not self.stack:
            self.seen.unmatched_close += 1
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
    }


def strip_comment(line):
    """Drop a trailing unquoted `#` comment."""
    quote = None
    for i, c in enumerate(line):
        if quote:
            if c == quote:
                quote = None
            continue
        if c in "\"'":
            quote = c
        elif c == "#" and starts_comment(line, i):
            return line[:i]
    return line


def is_case_label(line):
    """True for a `case` pattern label with no command on the line.

    Quote-aware: the line must close exactly one paren it never opened
    and end there, which covers `*)`, `a | x)`, `"hello world")`, `'')`
    and the `(a|b)` form, while rejecting `x) echo x ;;` (traced) and
    ordinary code containing balanced parens.
    """
    body = strip_comment(line).rstrip()
    if not body.endswith(")"):
        return False
    lexer = ShellLexer()
    seen = lexer.scan(body.strip().removeprefix("("))
    if lexer.quote or lexer.stack:
        return False
    return seen.unmatched_close == 1


def never_traced(line):
    """True for a statement line that runs without a trace record."""
    if not line.strip() or line.lstrip().startswith("#"):
        return True
    return any(
        r.match(line)
        for r in (xtrace_off_re, structural_re, func_hdr_re, func_hdr_kw_re)
    )


def is_redirected_terminator(line, has_subst):
    """True for `done <file` and the like: no command, no substitution."""
    m = terminator_redir_re.match(strip_comment(line))
    if not m or has_subst:
        return False
    return not re.search(r"(\|\||&&|\||;)", m.group("rest"))


def starts_command(line, prev_code):
    """True when a backslash continuation begins a new command, which an
    operator at either join point signals."""
    if cont_op_head_re.match(line):
        return True
    tail = strip_comment(prev_code).rstrip()
    if tail.endswith("\\"):
        tail = tail[:-1].rstrip()
    return bool(cont_op_tail_re.search(tail))


class LineClassifier:
    """Feed it a script's lines in order; read `exec_lines` and `alias`.

    `exec_lines` is the set of physical lines that belong in the lcov
    denominator. `alias` maps every other physical line of a multi-line
    statement (and here-doc bodies) onto that statement's denominator
    line, so a trace record landing on a later physical line still counts
    as a hit for the statement.
    """

    def __init__(self):
        self.exec_lines = set()
        self.alias = {}
        self.lexer = ShellLexer()
        self.heredocs = []  # still to come, the open one first
        self.stmt_start = 1
        self.continues = None  # None / "quote" / "backslash"
        self.prev_code = ""
        self.has_subst = False  # anywhere in the statement so far
        self.case_depth = 0
        self.excluding = False
        self.xtrace_disabled = False

    def feed(self, lineno, line, next_line):
        if self.heredocs:
            self._heredoc_body(lineno, line)
            return
        is_start = self.continues is None
        if is_start:
            self.stmt_start = lineno
            self.has_subst = False
        seen = self.lexer.scan(line)
        self.has_subst = self.has_subst or seen.has_subst

        self._record(lineno, self._verdict(line, next_line, seen))
        self._follow_markers(line)
        if is_start:
            self._follow_statement(line)

        self.heredocs.extend(seen.heredocs)
        if self.lexer.inside_word():
            self.continues = "quote"
        else:
            self.continues = "backslash" if seen.ends_with_backslash else None
        self.prev_code = line

    def _heredoc_body(self, lineno, line):
        """Here-doc bodies are data, not commands. Fold them onto the
        statement that opened them so a stray record can't invent a
        denominator entry."""
        self.alias[lineno] = self.stmt_start
        term, strip_tabs = self.heredocs[0]
        probe = line.lstrip("\t") if strip_tabs else line
        if probe.strip() == term:
            self.heredocs.pop(0)

    def _verdict(self, line, next_line, seen):
        """Return "exec" (denominator entry), "alias" (fold onto the
        statement's first line) or "skip" (not measurable at all)."""
        if self._is_excluded(line):
            return "skip"
        if self.continues == "quote":
            return "alias"
        if self.continues == "backslash":
            return "exec" if starts_command(line, self.prev_code) else "alias"
        if never_traced(line) or is_redirected_terminator(line, self.has_subst):
            return "skip"
        if self.case_depth > 0 and is_case_label(line):
            return "skip"
        if self._is_reported_elsewhere(line, next_line, seen):
            return "skip"
        return "exec"

    def _is_excluded(self, line):
        return (
            self.excluding
            or self.xtrace_disabled
            or any(r.search(line) for r in (excl_start_re, excl_stop_re, excl_line_re))
        )

    def _is_reported_elsewhere(self, line, next_line, seen):
        """True for a statement head whose trace line depends on the bash."""
        # `done < <(` whose process substitution spans lines is a
        # version-dependent attribution. bash 5.x runs the substitution's
        # body at the closing paren, which folds onto this line; bash 3.2
        # attributes it to the `while`/`for` header instead, leaving the
        # whole `done < <( … )` region with no record at all. Excluded, so
        # the denominator agrees across versions.
        #
        # structural_re drops the single-line `done < <(cmd)`.
        if self.lexer.inside_word():
            return bool(terminator_redir_re.match(strip_comment(line)))
        # Which bash you run also decides where the head of a
        # backslash-joined `&&`/`||` list is reported:
        #
        #     true \
        #       && echo hi
        #
        # bash 5.3 traces `true` at its own line; bash 5.2 — every current
        # Linux runner — traces it at the `&&` line, which then carries two
        # records and leaves the head permanently unhittable. Dropping the
        # head makes the denominator identical on both, at the cost of one
        # covered line on 5.3. The operator line keeps its own entry, so a
        # short-circuited right-hand side is still reported as missed.
        #
        # Narrow on purpose: only the STATEMENT-START head, and only for
        # `&&`/`||`. An intermediate `&& cmd \` in a longer chain is traced
        # on both (observed), as are `|`, `;` and a trailing-operator join
        # (`true && \`), so all of those keep their line.
        return seen.ends_with_backslash and bool(cont_andor_re.match(next_line))

    def _record(self, lineno, verdict):
        if verdict == "exec":
            self.exec_lines.add(lineno)
            self.stmt_start = lineno
        elif verdict == "alias":
            self.alias[lineno] = self.stmt_start

    def _follow_markers(self, line):
        if excl_start_re.search(line):
            self.excluding = True
        elif excl_stop_re.search(line):
            self.excluding = False

    def _follow_statement(self, line):
        """Follow `set +x` and the nesting of `case` from a first line."""
        if xtrace_off_re.match(line):
            self.xtrace_disabled = True
        if self.excluding:
            return
        if case_open_re.match(line):
            self.case_depth += 1
        elif esac_re.match(line):
            self.case_depth = max(0, self.case_depth - 1)


def analyze(path):
    """Return (executable_lines, alias) for one shell file; see
    LineClassifier. An unreadable file has neither."""
    try:
        with open(path, "r", errors="replace") as f:
            text = f.read().splitlines()
    except OSError:
        return set(), {}
    classifier = LineClassifier()
    for lineno, (line, next_line) in enumerate(zip(text, [*text[1:], ""]), 1):
        classifier.feed(lineno, line, next_line)
    return classifier.exec_lines, classifier.alias
