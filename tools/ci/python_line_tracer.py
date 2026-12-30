# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Record which lines every python3 process runs.

tools/ci/python_coverage.py installs a copy of this beside a .pth file that
imports it, with OUT filled in: tests start python3 with an empty environment,
so it cannot come from there. It never fails the program it is
in: without sys.monitoring (Python 3.12), or where OUT cannot be written, the
run is simply not counted.
"""
import hashlib
import os
import sys

OUT = ""
START = os.urandom(6).hex()  # process numbers come again
# As they are now: a test may put its own function in their place.
OPEN, WRITE, CLOSE = os.open, os.write, os.close


def digest(path: str) -> str:
    """The SHA-256 of a file. Tests run copies, and this says of what."""
    with open(path, "rb") as source:
        return hashlib.sha256(source.read()).hexdigest()


def note(path: str, line: int, digests: dict[str, str]) -> None:
    """Append `digest<TAB>line` to the file of this process, at once.

    A test may kill the server it has started, so nothing waits for the end.
    The file is not kept open: a program may close or count its descriptors.
    """
    try:
        if path not in digests:
            digests[path] = digest(path)
        out = OPEN(f"{OUT}/{os.getpid()}-{START}", os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o666)
        try:
            WRITE(out, f"{digests[path]}\t{line}\n".encode())
        finally:
            CLOSE(out)
    except OSError:
        pass  # a file that is gone, or no place to write


def start() -> None:
    """Note each line once; a line seen is switched off, so the cost stays small."""
    monitoring = getattr(sys, "monitoring", None)
    if not OUT or monitoring is None:
        return
    digests: dict[str, str] = {}
    library = tuple({os.path.dirname(os.__file__) + os.sep, os.path.dirname(os.path.abspath(__file__)) + os.sep, "<"})

    def line_ran(code, line):  # type: ignore[no-untyped-def]
        if not code.co_filename.startswith(library):
            note(os.path.abspath(code.co_filename), line, digests)
        return monitoring.DISABLE

    try:
        monitoring.use_tool_id(monitoring.COVERAGE_ID, "dot-lines")
    except ValueError:
        return  # another coverage tool is at work
    monitoring.register_callback(monitoring.COVERAGE_ID, monitoring.events.LINE, line_ran)
    monitoring.set_events(monitoring.COVERAGE_ID, monitoring.events.LINE)


start()
