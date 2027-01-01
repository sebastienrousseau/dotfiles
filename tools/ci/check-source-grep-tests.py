#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Reject tests that inspect source text instead of running the code.

A test that greps `plugins/doctor/libexec/rollback.sh` for a regex proves the
text is there, not that the behaviour holds: it passes with the guard
inverted and fails when the line is merely reworded. The mutation gate
(tools/ci/mutation-test.py) cannot count such a test as a kill, and a
suite built from them reports coverage it does not have.

    tools/ci/check-source-grep-tests.py                   # CI: no regression
    tools/ci/check-source-grep-tests.py --report          # counts only
    tools/ci/check-source-grep-tests.py --write-baseline  # ratchet down

tools/ci/source-grep-baseline.txt can record how many lines a file may
have. A file it does not name, or one above its count, fails. It is empty.

A test whose job *is* the source text (a lint, a naming convention, a
header check) declares it in its first 30 lines:

    # test-kind: structural
    # test-kind: structural except scripts/qa/check-version-consistency.sh

The lint skips a structural test, and the mutation gate does not count
its kills (except on the listed sources, which it exercises
behaviourally). The declaration lives in the test, so there is no
separate list to keep in step.

What counts as inspecting source text: a text tool (grep, rg, awk, sed,
cat, head, tail, wc, diff, cmp, shellcheck, shfmt, `bash -n`) or a
file-content assertion (assert_file_contains, assert_file_not_contains)
whose operand is a repository source path: a literal rooted at
$REPO_ROOT (or ROOT, REPO, PROJECT_ROOT, DOTFILES_ROOT, SRC_DIR,
SOURCE_DIR, or a $SCRIPT_DIR/../.. walk), or a variable the test
assigned such a path to or loops over such files with. Every path of the repository is source except
prose and the tests themselves (PROSE_RE), so a new folder is covered
the day it is added. A tool in a `$(...)`, or in a string, counts when an
assertion or a `[[ ]]` judges what it prints. Running the file (`bash "$X"`, `source`,
`"$X" args`), copying it into a fixture, writing to it, or testing that
it exists is not inspection. A workflow or another configuration file is
read as data: tests/framework/config_query.sh parses it, and the test
asserts on the structure or runs the step. The lint reads lines, not
shell: a path handed to a function as an argument escapes it.

A second rule covers the feature-matrix suites: a `fm_expect_rc_in 0 1`
row whose test function asserts nothing about the output passes whether
the command worked or failed, so it is reported the same way.
"""

from __future__ import annotations

import argparse
import posixpath
import re
import sys
from pathlib import Path

MARKER_RE = re.compile(r"^#\s*test-kind:\s*structural\b(?:\s+except\s+(.+))?\s*$")

ROOT_VARS = r"(?:REPO_ROOT|ROOT|PROJECT_ROOT|DOTFILES_ROOT|DOTFILES_DIR|SRC_DIR|SOURCE_DIR|REPO)"
# "$REPO_ROOT/scripts/x.sh", ${ROOT}/lib/y, $SCRIPT_DIR/../../scripts/z
SOURCE_PATH_RE = re.compile(
    r"\$\{?(?:(?P<root>" + ROOT_VARS + r")\}?|SCRIPT_DIR\}?(?P<walk>(?:/\.\.)+))\"?/"
    r"(?P<path>[A-Za-z0-9_.$][^\s\"'|;&)]*)"
)
# What git tracks besides source: the tests, and documents for people. A
# test may compare output with a document; it proves nothing about the code
# by reading the code.
PROSE_RE = re.compile(
    r"(?:tests|LICENSES)(?:/|$)|docs(?:$|/$|/.*\.md$)|(?:[^/]+\.md|LICENSE-\w+|CITATION\.cff|DCO|llms\.txt)$"
)
# for f in "$REPO_ROOT"/scripts/*.sh; do … done
# while read -r f; do … done < <(find "$REPO_ROOT/scripts" -name "*.sh")
READ_RE = re.compile(r"^\s*while\s.*\bread\s(?:.*\s)?(\w+)\s*;\s*do\b")
LOOP_RE = re.compile(r"^\s*(?:for|while|until|select)\s.*;\s*do$")
DONE_RE = re.compile(r"^\s*done\b(.*)$")
FOR_RE = re.compile(r"^\s*for\s+(\w+)\s+in\s(.*)$")
ASSIGN_RE = re.compile(r"^\s*(?:local\s+|readonly\s+|declare\s+-?\w*\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$")

# `>"$X"` writes the file it names.
WRITE_RE = re.compile(r">>?\s*\"?\$[^\s\"]*\"?")
COPY_TOOLS = {"sed", "awk", "gawk", "cat", "head", "tail"}
COPY_RE = re.compile(r"(?<![\d&])>>?\s*\"?\$[^\s\"]*\"?\s*$")
# One record a line, with no other parser than awk.
TABLE_RE = re.compile(r"\.(?:sha256|tsv|txt|asc)$")
OUTPUT_RE = re.compile(r"`|\$\((?!cd\s[^&;]*&&\s*pwd\b)")
FIXTURE_RE = re.compile(r"\"?\$\{?(?!" + ROOT_VARS + r"\b|SCRIPT_DIR\b)[A-Za-z_]\w*\}?/")
# Where a line judges a value: what a $(...) after it prints is the verdict.
JUDGE_RE = re.compile(r"(?:^|[;&|({!]|\b(?:if|elif|while|until|then|else|do))\s*(?:assert_\w+|\[\[?)\s")

TEXT_TOOLS = {
    "grep", "egrep", "fgrep", "rg", "awk", "gawk", "sed", "cat", "head", "tail",
    "wc", "diff", "cmp", "shellcheck", "shfmt", "assert_file_contains",
    "assert_file_not_contains",
}
# assert_true "grep -q x '$F'"
STRING_RE = re.compile(r"\"(?:!\s+)?((?:" + "|".join(sorted(TEXT_TOOLS)) + r")\s.*?)(?<!\\)\"(?=\s|$)")
BASH_SYNTAX_RE = re.compile(r"\bbash\s+-n\b")
# The operand is executed, sourced, copied or existence-tested: fine.
NOT_INSPECTION_RE = re.compile(
    r"(?:^|[\s;&|(])(?:bash|sh|zsh|source|\.|cp|ln|chmod|install|exec|env|command|type|stat|realpath|readlink|dirname|basename|test|\[\[?)\s"
)


def structural(lines: list[str]) -> tuple[bool, list[str]]:
    for ln in lines[:30]:
        m = MARKER_RE.match(ln.strip())
        if m:
            return True, (m.group(1) or "").split()
    return False, []


def split_commands(line: str) -> list[str]:
    """Rough split on pipes and separators outside quotes."""
    out, buf, q = [], [], ""
    i = 0
    while i < len(line):
        c = line[i]
        if q:
            buf.append(c)
            if c == q:
                q = ""
        elif c in "\"'":
            q = c
            buf.append(c)
        elif c in "|;&":
            out.append("".join(buf))
            buf = []
        else:
            buf.append(c)
        i += 1
    out.append("".join(buf))
    return [s.strip() for s in out if s.strip()]


SUBSTITUTION_RE = re.compile(r'^[A-Za-z_][A-Za-z0-9_]*=\$?"?\$\((.*)$')


# awk '... or "$(sed -n ' with the program still open at the end of the line.
MULTILINE_RE = re.compile(r"\b(awk|sed)\s[^|;]*'[^']*$")
KEYWORDS_RE = re.compile(r"^(?:(?:if|elif|while|until|then|else|do|!)\s+)+")


def unwrap(cmd: str) -> str:
    """The command itself: without the `if !` before it, and out of
    `x=$(head -n 1 "$SRC")`, where it sits in a substitution."""
    cmd = KEYWORDS_RE.sub("", cmd)
    m = SUBSTITUTION_RE.match(cmd)
    return m.group(1) if m and m.group(1).split() else cmd


class Scope:
    """What a test's variables hold: repository source, or a sandbox."""

    def __init__(self, folder: str) -> None:
        self.folder = folder  # of the test: its $SCRIPT_DIR
        self.sources: dict[str, str] = {}
        self.sandboxes: set[str] = set()

    def path(self, text: str) -> str | None:
        """The first repository source path `text` spells out."""
        for m in SOURCE_PATH_RE.finditer(text):
            if m["root"] in self.sandboxes:
                continue
            base = self.folder + m["walk"] if m["walk"] else ""
            path = posixpath.normpath(posixpath.join(base, m["path"]))
            if path != "." and not path.startswith("..") and not PROSE_RE.match(path):
                return path
        return None

    def operand(self, cmd: str) -> str | None:
        """The source path `cmd` reads, or the `$variable` that holds one."""
        cmd = WRITE_RE.sub(" ", cmd)
        held = (v for v in self.sources if re.search(rf"\$\{{?{v}\}}?(?![A-Za-z0-9_])", cmd))
        return self.path(cmd) or next((f"${v}" for v in held), None)

    def assign(self, name: str, value: str) -> None:
        # REPO="$WORK/repo" is a fixture under a root's name. REPO_ROOT is
        # not taken over this way: a subshell may set it for a few lines.
        if re.fullmatch(ROOT_VARS, name) and name != "REPO_ROOT":
            fixture = "mktemp" in value or FIXTURE_RE.match(value)
            (self.sandboxes.add if fixture else self.sandboxes.discard)(name)
        # Not what a command printed, unless it is `cd ... && pwd`.
        path = None if OUTPUT_RE.search(value) else self.path(value)
        if path:
            self.sources[name] = path

    def feed(self, name: str, listing: str) -> None:
        """`name` runs over the files that `find` lists below a source path."""
        path = self.path(listing) if re.search(r"\bfind\s", listing) else None
        if path:
            self.sources[name] = path


def uses(tool: str, cmd: str, operand: str, path: str) -> bool:
    """Whether a text tool uses the file for something other than a verdict
    on its text: `awk -f prog.awk data` runs prog.awk, awk is the parser of a
    line table, and part of a script written to a file is there to be run."""
    if tool in COPY_TOOLS and COPY_RE.search(cmd):
        return True
    name = re.escape(operand.lstrip("$").split("/")[-1])
    return tool in ("awk", "gawk") and bool(
        TABLE_RE.search(path) or re.search(r"(?:^|\s)-f\s+\"?[^\s\"]*" + name, cmd)
    )


def inspection(cmd: str, scope: Scope) -> str | None:
    """How one command inspects source text, or None when it does not."""
    cmd = unwrap(cmd)
    tool = cmd.split()[0]
    is_text_tool = tool in TEXT_TOOLS
    # What is left without `bash -n` must not run the file either.
    checks_syntax = BASH_SYNTAX_RE.search(cmd) and not NOT_INSPECTION_RE.search(
        " " + BASH_SYNTAX_RE.sub("", cmd)
    )
    if not is_text_tool and not checks_syntax:
        return None
    operand = scope.operand(cmd)
    if operand is None:
        return None
    if uses(tool, cmd, operand, scope.sources.get(operand.lstrip("$"), operand)):
        return None
    return f"{tool if is_text_tool else 'bash -n'} reads source {operand}"


def without_comment(line: str) -> str:
    """`line` up to a `#` that starts a word outside quotes."""
    q = ""
    for i, c in enumerate(line):
        if q:
            q = "" if c == q else q
        elif c in "\"'":
            q = c
        elif c == "#" and (i == 0 or line[i - 1].isspace()):
            return line[:i]
    return line


def logical_lines(lines: list[str]) -> list[tuple[int, str]]:
    """Each command line with the number it starts on: a trailing backslash
    joins it to the next, and an awk or sed program that spans lines is
    joined to the operands after its closing quote."""
    out: list[tuple[int, str]] = []
    start, buf, program = 0, "", ""
    for n, raw in enumerate(lines, 1):
        line = without_comment(raw)
        if program:
            if raw.count("'") % 2:
                out.append((n, program + " " + without_comment(raw.split("'", 1)[1])))
                program = ""
            continue
        buf, start = (buf + " " + line, start) if buf else (line, n)
        if buf.endswith("\\"):
            buf = buf[:-1]
            continue
        opened = MULTILINE_RE.search(buf)
        if opened and buf.count("'") % 2:
            program = opened.group(1)
        out.append((start, buf))
        buf = ""
    return out


def judged_commands(line: str) -> list[str]:
    """The body of each `$(...)` in an assertion or a `[[ ]]`, and each
    command an assertion is given as a string."""
    judge = JUDGE_RE.search(line)
    if not judge:
        return []
    bodies = STRING_RE.findall(line, judge.end())
    for m in re.finditer(r"\$\((?!\()", line[judge.end():]):
        rest = line[judge.end() + m.end():]
        depth = 1
        for i, c in enumerate(rest):
            depth += (c == "(") - (c == ")")
            if not depth:
                rest = rest[:i]
                break
        bodies.append(rest)
    return bodies


def read_loops(lines: list[tuple[int, str]]) -> dict[int, tuple[str, str]]:
    """Each `while read` loop, by the line it starts on: the last variable it
    reads and what feeds it, which stands after its `done`."""
    fed: dict[int, tuple[str, str]] = {}
    opened: list[tuple[int, str]] = []
    for n, line in lines:
        reads = READ_RE.match(line)
        if reads or LOOP_RE.match(line.rstrip()):
            opened.append((n, reads.group(1) if reads else ""))
        done = DONE_RE.match(line)
        if done and opened:
            start, name = opened.pop()
            if name:
                fed[start] = (name, done.group(1))
    return fed


def lint_file(path: Path, root: Path) -> list[tuple[int, str]]:
    lines = path.read_text(encoding="utf-8", errors="replace").split("\n")
    is_structural, _ = structural(lines)
    if is_structural:
        return []
    scope = Scope(path.relative_to(root).parent.as_posix())
    findings = permissive_rows(lines)
    joined = logical_lines(lines)
    loops = read_loops(joined)
    for n, line in joined:
        if n in loops:
            scope.feed(*loops[n])
        commands = split_commands(line)
        for body in judged_commands(line):
            commands += split_commands(body)
        # One finding per line: the first command that inspects.
        how = next(filter(None, (inspection(cmd, scope) for cmd in commands)), None)
        m = ASSIGN_RE.match(line) or FOR_RE.match(line)
        if how:
            findings.append((n, how))
        elif m:
            scope.assign(m.group(1), m.group(2))
    return sorted(findings)


FM_FUNC_RE = re.compile(r"^test_fm_\w+\(\)\s*\{")
FM_PERMISSIVE_RE = re.compile(r"^\s*fm_expect_rc_in\s+0\s+1\s*(?:#.*)?$")
FM_OUTCOME_RE = re.compile(r"\bfm_expect_(?:out|err|file|stdout|stderr|any)\w*\b")


def permissive_rows(lines: list[str]) -> list[tuple[int, str]]:
    """`fm_expect_rc_in 0 1` rows in a function with no outcome assertion."""
    out: list[tuple[int, str]] = []
    start = None
    blocks: list[tuple[int, int]] = []
    for i, ln in enumerate(lines):
        if FM_FUNC_RE.match(ln):
            if start is not None:
                blocks.append((start, i))
            start = i
    if start is not None:
        blocks.append((start, len(lines)))
    for a, b in blocks:
        body = lines[a:b]
        if any(FM_OUTCOME_RE.search(x) for x in body):
            continue
        for j, x in enumerate(body):
            if FM_PERMISSIVE_RE.match(x):
                out.append((a + j + 1, "fm_expect_rc_in 0 1 with no outcome assertion"))
    return out


def load_baseline(path: Path) -> dict[str, int]:
    out: dict[str, int] = {}
    if path.is_file():
        for ln in path.read_text().splitlines():
            ln = ln.split("#", 1)[0].strip()
            if ln:
                count, file = ln.split(None, 1)
                out[file.strip()] = int(count)
    return out


Findings = dict[str, list[tuple[int, str]]]


def parse_args(argv: list[str] | None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--root", default=".")
    ap.add_argument(
        "--baseline",
        default="tools/ci/source-grep-baseline.txt",
        help="per-file ceilings (repo-relative); absent means every finding fails",
    )
    ap.add_argument("--report", action="store_true", help="print counts, never fail")
    ap.add_argument(
        "--write-baseline", action="store_true", help="record current counts as the ceiling"
    )
    ap.add_argument("files", nargs="*", help="limit to these test files")
    return ap.parse_args(argv)


def tests_to_lint(root: Path, files: list[str]) -> list[Path]:
    if files:
        return [root / f for f in files]
    return sorted(
        p for p in (root / "tests").rglob("test_*.sh")
        if p.is_file() and "framework" not in p.parts and "fixtures" not in p.parts
    )


def write_baseline(path: Path, found: Findings) -> None:
    body = "".join(f"{len(v):4d} {k}\n" for k, v in sorted(found.items()))
    path.write_text(
        "# Source-grep ceilings per test file, written by\n"
        "#   tools/ci/check-source-grep-tests.py --write-baseline\n"
        "# A file may only go down. Fix a test, then rewrite this file.\n"
        + body
    )


def report_excess(file: str, findings: list[tuple[int, str]], ceiling: int | None) -> None:
    for n, why in findings:
        print(f"{file}:{n}: {why}")
    if ceiling is None:
        print(f"{file}: not in the baseline; a new test must run the code", file=sys.stderr)
    else:
        print(f"{file}: {len(findings)} line(s), ceiling {ceiling}", file=sys.stderr)


def check_ceilings(found: Findings, baseline: dict[str, int]) -> int:
    """Report each file above its ceiling; return the exit status."""
    failed = False
    slack = 0
    for file, findings in sorted(found.items()):
        ceiling = baseline.get(file)
        if ceiling is not None and len(findings) <= ceiling:
            slack += ceiling - len(findings)
            continue
        failed = True
        report_excess(file, findings, ceiling)
    if failed:
        print(
            "Rewrite each case to run the code and assert the outcome, or declare\n"
            "`# test-kind: structural` in the file's first 30 lines if inspecting\n"
            "source text is the test's purpose.",
            file=sys.stderr,
        )
        return 1
    if slack:
        print(
            f"{slack} line(s) below the ceiling: run --write-baseline to ratchet down",
            file=sys.stderr,
        )
    return 0


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    root = Path(args.root).resolve()
    tests = tests_to_lint(root, args.files)
    found: Findings = {}
    for t in tests:
        findings = lint_file(t, root)
        if findings:
            found[str(t.relative_to(root))] = findings
    total = sum(len(v) for v in found.values())

    if args.write_baseline:
        write_baseline(root / args.baseline, found)
        print(f"baseline: {len(found)} file(s), {total} line(s) -> {args.baseline}")
        return 0
    print(
        f"source-grep tests: {len(found)} file(s), {total} line(s) inspect source text "
        f"({len(tests)} tests scanned)",
        file=sys.stderr,
    )
    if args.report:
        return 0
    return check_ceilings(found, load_baseline(root / args.baseline))


if __name__ == "__main__":
    sys.exit(main())
