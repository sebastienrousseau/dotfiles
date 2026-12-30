# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""check-unrun-lines.py: the list of lines that no test runs is exact, both ways."""
import hashlib
import pathlib
import subprocess
import sys
import tomllib
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "framework"))
from python_programs import ROOT, InAFolder, load, said  # the folder is known only now


class UnrunLines(InAFolder):
    tool = load("tools/ci/check-unrun-lines.py")

    def listed(self, *entries: tuple[str, list[str]], **other):
        """Write the list, with one entry for each (file, lines)."""
        rows = []
        for name, lines in entries:
            entry = {"file": name, "reason": "root", "why": "it asks sudo", "lines": lines, **other}
            rows += ["[[unrun]]", *(f"{key} = {value!r}" for key, value in entry.items())]
        self.write(self.tool.LIST, "\n".join(rows) + "\n")

    def check(self, *args) -> tuple[object, list[str]]:
        status, text = said(self.tool.main, ["--root", str(self.dir), *map(str, args)])
        return status, text.splitlines()

    def track(self, *names: str):
        for words in (["init", "-q"], ["add", *names]):
            subprocess.run(["git", "-C", str(self.dir), *words], check=True)

    def shell(self, *hits: int):
        """Measure a script of four lines, of which these numbers ran."""
        self.write("bin/tool", "#!/bin/sh\nfirst\n  same\nsame\n")
        rows = [f"SF:{self.dir.resolve()}/bin/tool", *(f"DA:{n},{int(n in hits)}" for n in (2, 3, 4)), "end_of_record"]
        return self.check("--shell", self.write("lcov.info", "\n".join(rows) + "\n"))

    def test_every_line_is_run_or_listed(self):
        self.listed()
        self.assertEqual(self.shell(2, 3, 4), (0, ["unrun lines: shell: 1 files, 0 lines that no test runs"]))
        self.listed(("bin/tool", ["first"]))
        self.assertEqual(self.shell(3, 4), (0, ["unrun lines: shell: 1 files, 1 lines that no test runs"]))

    def test_an_open_line_must_be_listed(self):
        self.listed()
        status, text = self.shell(3, 4)
        self.assertEqual((status, text[0]), (1, "bin/tool:2: no test runs this line: first"))

    def test_a_line_is_listed_as_often_as_it_is_open(self):
        self.listed(("bin/tool", ["same"]))
        status, text = self.shell(2)
        self.assertEqual((status, text[0]), (1, "bin/tool:4: no test runs this line: same"))
        self.listed(("bin/tool", ["same", "same"]))
        self.assertEqual(self.shell(2)[0], 0)

    def test_a_listed_line_must_be_open(self):
        for name in ("bin/tool", "bin/gone"):
            self.listed((name, ["first"]))
            status, text = self.shell(2, 3, 4)
            self.assertEqual((status, text[0]), (
                1, f"{name}: a test runs this line, or it is gone; take it out of {self.tool.LIST}: first"))

    def test_only_three_reasons_count(self):
        self.listed(("bin/tool", ["first"]), reason="hard to test")
        self.assertEqual(self.shell(3, 4)[1][0], "bin/tool: the reason must be one of: another system, root, network")
        self.listed(("bin/tool", []), why="")
        self.assertEqual(self.shell(2, 3, 4)[1][:2],
                         ["bin/tool: say why no test can run it", "bin/tool: name its lines"])
        self.write(self.tool.LIST, '[[unrun]]\nlines = ["y"]\nwhy = "x"\n')
        self.assertEqual(self.shell(2, 3, 4)[1][0],
                         "an entry that names no file: the reason must be one of: another system, root, network")

    def test_python_is_measured_file_by_file(self):
        self.write("tool.py", "import sys\nif sys.argv[1:]:\n    print(1)\n")
        self.write("other.py", "x = 1\n")
        self.track("tool.py", "other.py")
        digest = hashlib.sha256((self.dir / "tool.py").read_bytes()).hexdigest()
        self.write("out/1", f"{digest}\t1\n{digest}\t2\n")
        self.listed(("tool.py", ["print(1)"]), ("bin/shell-is-not-measured", ["x"]))
        status, text = self.check("--python", self.dir / "out")
        self.assertEqual((status, text[0]), (1, "other.py:1: no test runs this line: x = 1"))

    def test_a_go_module_answers_for_its_own_files(self):
        self.write("core/go.mod", "module example.invalid/core\n")
        self.write("core/a.go", "package core\nfunc a() {\n\tif b() {\n\t\tc()\n\t}\n\td()\n}\n")
        self.write("core/a_other.go", "package core\nfunc b() bool { return false }\n")
        self.write("core/types.go", "package core\ntype t int\n")
        self.write("core/a_test.go", "package core\nfunc c() {}\n")
        self.write("core/testdata/main.go", "package main\nfunc main() {}\n")
        self.write("other/x.go", "package other\nfunc x() {}\n")
        self.track("core", "other")
        rows = ["mode: atomic", "example.invalid/core/a.go:2.10,3.9 1 4", "example.invalid/core/a.go:3.9,5.3 1 0",
                "example.invalid/core/a.go:6.2,6.5 1 0", "example.invalid/core/a.go:2.10,3.9 1 0"]
        profile = self.write("cov.out", "\n".join(rows) + "\n")
        self.listed(("core/a.go", ["c()"]), ("cored/b.go", ["not of this module"]))
        status, text = self.check("--go", "core/", profile)
        self.assertEqual((status, text), (1, ["core/a.go:6: no test runs this line: d()",
                                              "core/a_other.go:1: no test runs this line: *",
                                              "unrun lines: go: 2 files, 3 lines that no test runs"]))
        self.listed(("core/a.go", ["c()", "d()"]), ("core/a_other.go", ["*"]))
        self.assertEqual(self.check("--go", "core", profile)[0], 0)
        self.write("core/go.mod", "go 1.26\n")
        self.assertEqual(self.check("--go", "core", profile)[0], "unrun lines: core/go.mod names no module")

    def test_nothing_measured_is_no_answer(self):
        self.listed()
        for args in ((), ("--python", self.dir / "none"), ("--shell", self.write("lcov.info", ""))):
            self.assertEqual(self.check(*args), (2, ["unrun lines: nothing was measured"]))

    def test_our_own_list_is_in_order(self):
        entries = tomllib.loads((ROOT / self.tool.LIST).read_text(encoding="utf-8")).get("unrun", [])
        self.assertEqual([fault for entry in entries for fault in self.tool.entry_faults(entry)], [])
        for entry in entries:
            text = [line.strip() for line in (ROOT / entry["file"]).read_text(encoding="utf-8").splitlines()]
            self.assertEqual([line for line in entry["lines"] if line not in [*text, "*"]], [], entry["file"])


if __name__ == "__main__":
    unittest.main()
