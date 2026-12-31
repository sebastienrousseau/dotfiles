# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Our Python programs as modules, for tests that call their functions.

`load` reads a program whatever its file is called, `said` gives what a function
returns with what it prints, and InAFolder gives each test a new folder.
"""
import contextlib
import importlib.util
import io
import pathlib
import sys
import tempfile
import types
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
for folder in ("tools/ci", "tools/docs", "plugins/theme/libexec", "plugins/ai/libexec"):
    sys.path.insert(0, str(ROOT / folder))


def load(rel: str) -> types.ModuleType:
    """One of our programs as a module, whatever its file is called."""
    name = pathlib.Path(rel).stem.replace("-", "_")
    spec = importlib.util.spec_from_file_location(name, ROOT / rel)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module  # dataclasses look their module up
    spec.loader.exec_module(module)
    return module


def said(function, *args) -> tuple[object, str]:
    """What a function returns, or its exit status, and what it prints."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
        try:
            answer = function(*args)
        except SystemExit as end:
            answer = end.code
    return answer, out.getvalue()


class InAFolder(unittest.TestCase):
    """Each test has a new folder, self.dir."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = pathlib.Path(folder.name)

    def write(self, rel: str, text: str) -> pathlib.Path:
        path = self.dir / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path
