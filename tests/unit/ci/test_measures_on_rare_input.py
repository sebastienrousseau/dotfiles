# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The programs of tools/ci that measure, on input we do not have today."""
import json
import pathlib
import subprocess
import sys
import threading
import types
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "framework"))
from python_programs import InAFolder, load, said  # the folder is known only now


class Complexity(InAFolder):
    cx = load("tools/ci/complexity_polyglot.py")

    def test_a_linter_message_without_a_number_is_an_error(self):
        with self.assertRaisesRegex(RuntimeError, "no measure in linter message: 'fine'"):
            self.cx._value("fine")

    def test_a_go_function_keeps_its_receiver(self):
        self.assertEqual(self.cx.go_func_name("var x = 1"), "<unknown>")
        name = self.cx.go_func_name("func (s *Server) Run(x int) int {")
        self.assertEqual(name, "(*Server).Run")
        pattern = self.cx.go_source_regex(name)
        self.assertRegex("func (s *Server) Run(x int) int {", pattern)
        self.assertNotRegex("func (s Server) Run(x int) int {", pattern)
        self.assertNotRegex("func (s *Server) Runs() {", pattern)

    def test_a_linter_that_fails_stops_the_measurement(self):
        failed = subprocess.CompletedProcess([], 3, "", "no such linter\n")
        with mock.patch.object(self.cx.subprocess, "run", return_value=failed), \
                self.assertRaisesRegex(RuntimeError, r"golangci-lint failed in core \(GOOS=linux\):\nno such linter"):
            self.cx.golangci_issues("core", "linux")

    def test_a_failed_measurement_is_status_two(self):
        with mock.patch.object(self.cx, "run", side_effect=RuntimeError("no linter")), \
                mock.patch.object(sys, "argv", ["complexity", "--lang", "go"]):
            self.assertEqual(said(self.cx.main), (2, "complexity: measurement failed: no linter\n"))

    def test_the_report_has_the_worst_function_first(self):
        units = [self.cx.Unit("python", "a.py", name, 7, {"cc": cc, "cog": 1, "nloc": 2})
                 for name, cc in (("small", 2), ("big", 40), ("middle", 5))]
        _, text = said(self.cx.report, "python", units, 2)
        heading, *rows = text.splitlines()
        self.assertTrue(heading.startswith("[python]"))
        self.assertEqual([row.split()[-1] for row in rows], ["*a.py::big:7", "a.py::middle:7"])

    def test_only_one_plain_word_is_a_name(self):
        shell = load("tools/ci/complexity.py")
        word = {"Type": "Lit", "Value": "a"}
        self.assertEqual([shell._lit(w) for w in ({"Parts": [word]}, {"Parts": [word, word]}, None)], ["a", None, None])

    def test_a_report_judges_nothing(self):
        asked = types.SimpleNamespace(report=True, n=1)
        with mock.patch.multiple(self.cx, warn_unpinned=mock.DEFAULT, check=mock.DEFAULT, measure_go=list) as stand_ins:
            self.assertEqual(said(self.cx.run, "go", asked)[0], [])
        stand_ins["check"].assert_not_called()

    def test_a_module_without_the_exclusion_block_is_a_problem(self):
        with mock.patch.multiple(self.cx, ROOT=self.dir, go_modules=lambda: ["mod"]):
            self.assertIn(f"mod/.golangci.yml: no '{self.cx.BEGIN}' block", self.cx.sync_go_configs({}, write=True))


class Mutation(InAFolder):
    engine = load("tools/ci/mutation-test.py")
    select = load("tools/ci/mutation_select.py")

    def test_escaped_quotes_do_not_end_a_string(self):
        for line, outside in ((r'a "b\"c" d', "a | d"), (r"a \"b # c", r"a \"b ")):
            spans = self.engine.unquoted_spans(line)
            self.assertEqual("|".join(line[a:b] for a, b in spans if a < b), outside)

    def test_a_copied_tree_keeps_its_links(self):
        root = self.dir / "root"
        self.write("root/real.sh", "echo\n")
        (root / "link.sh").symlink_to("real.sh")
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        self.engine.copy_tree(root, self.dir / "copy")
        self.assertEqual((self.dir / "copy/link.sh").readlink(), pathlib.Path("real.sh"))
        head = subprocess.run(["git", "-C", str(self.dir / "copy"), "ls-tree", "--name-only", "HEAD"], capture_output=True, text=True, check=True)
        self.assertEqual(head.stdout.split(), ["link.sh", "real.sh"], "and has a commit, to clone")

    def test_a_straggler_does_not_hold_the_reap(self):
        child = mock.Mock(pid=4242)
        child.communicate.side_effect = subprocess.TimeoutExpired("test", 5)
        with mock.patch.object(self.engine.os, "killpg", side_effect=ProcessLookupError):
            self.engine.kill_session(child)
        child.kill.assert_called_once_with()

    def test_a_worker_waits_for_a_free_copy(self):
        pool = self.engine.Pool.__new__(self.engine.Pool)
        pool.free, pool.cv = [], threading.Condition()
        got = []
        worker = threading.Thread(target=lambda: got.append(pool.acquire()))
        waiting = threading.Event()
        wait = pool.cv.wait
        pool.cv.wait = lambda: (waiting.set(), wait())
        worker.start()
        self.assertTrue(waiting.wait(10))
        self.assertEqual(got, [])
        pool.release(self.dir)
        worker.join(10)
        self.assertEqual(got, [self.dir])

    def test_a_fault_without_a_test_is_told_to_github(self):
        fault = types.SimpleNamespace(path="a.sh", line=3, operator="negate", description="if turned round",
                                      original="if a", mutated="if ! a", status="no-tests")
        report = types.SimpleNamespace(mutants=[fault], counts=lambda: {"no-tests": 1}, score=lambda: 0.0)
        asked = mock.Mock(github=True, min_score=0, json=None, summary=None)
        _, text = said(self.engine._finish, report, asked)
        self.assertIn("::error file=a.sh,line=3,title=Surviving mutant (negate)::"
                      "if turned round: no behavioural test exercises this file\n", text)

    def test_a_script_is_known_by_how_it_is_called(self):
        needles = self.select.needles_for("scripts/dot/commands/sync.sh")
        self.assertLessEqual({"dot sync", "cmd_sync"}, set(needles))
        self.assertLessEqual({"dot theme", "dot-theme", "cmd_list"},
                             set(self.select.needles_for("plugins/theme/libexec/list.sh")))
        self.assertIn("bin/dot", self.select.needles_for("bin/dot"))

    def test_only_shell_files_are_shell(self):
        self.assertFalse(self.select.is_shell_file(self.dir / "gone"))
        self.assertFalse(self.select.is_shell_file(self.write("a.sh.tmpl", "#!/bin/sh\n")))
        self.assertTrue(self.select.is_shell_file(self.write("program", "#!/bin/sh\n")))

    def test_the_map_of_tests_skips_comments(self):
        rows = self.write("map", "# a comment\na.sh one two # why\n\na.sh three\n")
        self.assertEqual(self.select.load_map(rows), {"a.sh": ["one", "two", "three"]})
        self.assertEqual(self.select.load_map(self.dir / "none"), {})

    def test_a_script_gone_since_the_listing_has_no_say(self):
        self.write("lib/a.sh", "true\n")
        self.write("lib/b.sh", 'source "$DIR/a.sh"\n')
        index = self.select.TestIndex(self.dir, {})
        self.assertEqual(index.parents("top.sh"), [])
        self.assertEqual(index.parents("lib/a.sh"), ["lib/b.sh"])
        (self.dir / "lib/b.sh").unlink()
        self.assertEqual(index.parents("lib/a.sh"), [])

    def test_a_structural_marker_can_except_a_script(self):
        self.write("tests/unit/test_a.sh", "# test-kind: structural except lib/a.sh\nlib/a.sh lib/b.sh\n")
        index = self.select.TestIndex(self.dir, {})
        self.assertEqual(index.related("lib/a.sh"), ["tests/unit/test_a.sh"])
        self.assertEqual(index.related("lib/b.sh"), [])


class ShellLines(unittest.TestCase):
    lexer = load("tools/ci/shell_lexer.py")

    def test_a_script_that_is_gone_has_no_lines(self):
        self.assertEqual(load("tools/ci/shell_trace_lines.py").analyze("/none/at/all.sh"), (set(), {}))

    def after(self, line: str):
        lexer = self.lexer.ShellLexer()
        return lexer.scan(line), lexer

    def test_a_substitution_inside_a_default_is_followed(self):
        seen, lexer = self.after('a="${b:-`echo "x"`}" c')
        self.assertTrue(seen.has_subst)
        self.assertFalse(lexer.inside_word())
        self.assertTrue(self.after('a="${b:-`echo "x"')[1].inside_word())

    def test_a_shift_is_no_here_document(self):
        self.assertEqual(self.after("let a=1<<$b")[0].heredocs, [])
        self.assertEqual(self.after("cat <<-END")[0].heredocs, [("END", True)])

    def test_a_parenthesis_in_a_pattern_closes_nothing(self):
        seen, lexer = self.after("[[ $a =~ ^[)]$ ]]")
        self.assertEqual((seen.unmatched_close, lexer.stack), (0, []))
        self.assertEqual(len(self.after("[[ $a =~ ^[)]$ &&")[1].stack), 1)


class LineTracer(InAFolder):
    """tools/ci/python_line_tracer.py, with a stand-in for sys.monitoring."""

    tracer = load("tools/ci/python_line_tracer.py")

    def line_ran(self, monitoring, out="out"):
        """Start the tracer; return what is called for each line."""
        self.enterContext(mock.patch.multiple(self.tracer, OUT=str(self.dir / out),
                                              sys=types.SimpleNamespace(monitoring=monitoring)))
        self.tracer.start()
        if monitoring and monitoring.register_callback.called:
            return monitoring.register_callback.call_args.args[-1]
        return None

    def monitoring(self):
        return mock.Mock(COVERAGE_ID=1, DISABLE="off", events=types.SimpleNamespace(LINE=32))

    def test_each_line_is_noted_at_once_for_the_file_it_is_in(self):
        (self.dir / "out").mkdir()
        line_ran = self.line_ran(self.monitoring())
        ours, gone = self.write("ours.py", "a\nb\n"), self.dir / "gone.py"
        for file, line in ((str(ours), 2), (str(ours), 1), (str(gone), 1), ("<string>", 5), (json.__file__, 9)):
            self.assertEqual(line_ran(types.SimpleNamespace(co_filename=file), line), "off")
        [record] = (self.dir / "out").iterdir()
        digest = self.tracer.digest(str(ours))
        self.assertEqual(record.read_text(), f"{digest}\t2\n{digest}\t1\n")

    def test_a_program_is_not_failed_by_its_tracer(self):
        self.assertIsNone(self.line_ran(None))
        busy = self.monitoring()
        busy.use_tool_id.side_effect = ValueError("in use")
        self.assertIsNone(self.line_ran(busy))
        busy.set_events.assert_not_called()
        line_ran = self.line_ran(self.monitoring(), "none")
        self.assertEqual(line_ran(types.SimpleNamespace(co_filename=__file__), 1), "off")
        self.assertEqual(list(self.dir.iterdir()), [])


class Measures(unittest.TestCase):
    def test_no_samples_give_no_interval(self):
        speed = load("tools/ci/perf-ab.py")
        self.assertEqual(speed.bootstrap_ci([]), (0.0, 0.0))
        self.assertEqual(speed.bootstrap_ci([3.0]), (3.0, 3.0))

    def test_a_cost_that_was_not_measured_is_no_pass(self):
        cost = load("tools/ci/perf-cost-ab.py")
        with self.assertRaisesRegex(RuntimeError, "no instructions for dot version"):
            cost.compare("version", {"instructions": 5}, {"instructions": 0}, 3.0)


if __name__ == "__main__":
    unittest.main()
