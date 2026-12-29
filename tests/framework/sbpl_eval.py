#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Would a macOS sandbox profile allow an operation? For hosts without
sandbox-exec: reads the subset of the profile language that
lib/dot/agent-sandbox.sh writes, and answers by its rule, the last matching
one wins. It checks what the profile says, not how macOS enforces it.

    sbpl_eval.py PROFILE OPERATION SUBJECT     prints yes or no
    sbpl_eval.py PROFILE -                     the same for each line on stdin,
                                               "operation<TAB>subject"
    sbpl_eval.py PROFILE --rules               prints each rule on a line

SUBJECT is a path, a mach or sysctl name, ip:ADDRESS or unix:PATH for a
socket, or - for an operation with none. An unknown filter is an error, so
a new kind of rule cannot pass unread.
"""

from __future__ import annotations

import re
import sys

TOKEN = re.compile(r';[^\n]*|#"((?:[^"])*)"|"((?:\\.|[^"\\])*)"|([()])|([^\s()";]+)')


def parse(text: str) -> list:
    """The profile as nested lists; a string is ("str", value)."""
    stack: list[list] = [[]]
    pos = 0
    while pos < len(text):
        if text[pos].isspace():
            pos += 1
            continue
        match = TOKEN.match(text, pos)
        if not match:
            raise SystemExit(f"sbpl_eval: cannot read {text[pos:pos + 40]!r}")
        pos = match.end()
        raw, quoted, paren, word = match.groups()
        if paren == "(":
            stack.append([])
        elif paren == ")":
            done = stack.pop()
            if not stack:
                raise SystemExit("sbpl_eval: unbalanced )")
            stack[-1].append(done)
        elif word is not None:
            stack[-1].append(word)
        elif raw is not None or quoted is not None:
            stack[-1].append(("str", raw if raw is not None else re.sub(r"\\(.)", r"\1", quoted)))
    if len(stack) != 1:
        raise SystemExit("sbpl_eval: unbalanced (")
    return stack[0]


def matches(rule_filter: list, subject: str) -> bool:
    kind, value = rule_filter[0], rule_filter[1]
    value = value[1] if isinstance(value, tuple) else value
    if kind == "remote":  # (remote unix-socket (subpath ...))
        return subject.startswith("unix:") and matches(rule_filter[2], subject[5:])
    subject = subject.removeprefix("unix:")
    if kind in ("literal", "global-name", "sysctl-name"):
        return subject == value
    if kind == "subpath":
        return subject.startswith("/") and (value == "/" or subject == value or subject.startswith(value + "/"))
    if kind == "sysctl-name-prefix":
        return subject.startswith(value)
    if kind == "regex":
        return re.search(value, subject) is not None
    if kind in ("target", "ioctl-command", "iokit-registry-entry-class"):
        return False
    raise SystemExit(f"sbpl_eval: unknown filter {kind}")


def words(part) -> str:
    """A filter as plain words."""
    return part[1] if isinstance(part, tuple) else part if isinstance(part, str) else " ".join(map(words, part))


def show(rules: list) -> None:
    """Each rule on a line, its filters in order and each once."""
    for rule in rules:
        names = [part for part in rule if isinstance(part, str)]
        print(" ".join(names) + ": " + ", ".join(sorted({words(part) for part in rule if isinstance(part, list)})))


def answer_to(rules: list, operation: str, subject: str) -> str:
    """yes or no: what the last rule that matches says."""
    answer = "allow"
    for rule in rules:
        names = [part for part in rule[1:] if isinstance(part, str)]
        filters = [part for part in rule[1:] if isinstance(part, list)]
        named = any(name in ("default", operation) or name.endswith("*") and operation.startswith(name[:-1])
                    for name in names)
        if named and (not filters or any(matches(part, subject) for part in filters)):
            answer = rule[0]
    return "yes" if answer == "allow" else "no"


def main() -> int:
    rules = [rule for rule in parse(open(sys.argv[1], encoding="utf-8").read()) if rule[0] in ("allow", "deny")]
    if sys.argv[2] == "--rules":
        show(rules)
    elif sys.argv[2] == "-":
        for line in sys.stdin:
            print(answer_to(rules, *line.rstrip("\n").split("\t")))
    else:
        print(answer_to(rules, *sys.argv[2:4]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
