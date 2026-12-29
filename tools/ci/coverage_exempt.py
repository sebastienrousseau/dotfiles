# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The shell lines that no test in the coverage run can reach.

tools/ci/coverage-exempt.tsv names each with its reason:

    file TAB line TAB reason
    file TAB first line ... last line TAB reason

A line is named by its text and not its number, so the list outlives an edit
above it. Each text must stand in its file exactly once: a line that has gone,
or that could be one of two, is an error and not a silent hole.
"""

LIST = "tools/ci/coverage-exempt.tsv"
RANGE = " ... "


def _only_line(text, wanted):
    """The number of the one line that reads `wanted`."""
    found = [n for n, line in enumerate(text, 1) if line.strip() == wanted]
    if len(found) != 1:
        raise ValueError(f"{len(found)} lines read '{wanted}', and it must be one")
    return found[0]


def _entry(root, row):
    """One row of the list as (path, the numbers of its lines)."""
    fields = row.split("\t")
    if len(fields) != 3 or not all(field.strip() for field in fields):
        raise ValueError("a row is: file TAB line TAB reason")
    path = root / fields[0]
    if not path.is_file():
        raise ValueError(f"there is no file {fields[0]}")
    text = path.read_text(errors="replace").splitlines()
    first, _, last = fields[1].partition(RANGE)
    start = _only_line(text, first)
    end = _only_line(text, last) if last else start
    if end < start:
        raise ValueError(f"'{last}' stands above '{first}'")
    return str(path.resolve()), range(start, end + 1)


def read_exemptions(root):
    """Return ({path: {line numbers}}, [what is wrong with the list])."""
    exempt, wrong = {}, []
    try:
        rows = (root / LIST).read_text().splitlines()
    except FileNotFoundError:
        return exempt, wrong
    for number, row in enumerate(rows, 1):
        if not row.strip() or row.startswith("#"):
            continue
        try:
            path, lines = _entry(root, row)
        except ValueError as error:
            wrong.append(f"{LIST}:{number}: {error}")
            continue
        exempt.setdefault(path, set()).update(lines)
    return exempt, wrong
