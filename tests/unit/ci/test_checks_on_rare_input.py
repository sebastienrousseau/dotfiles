# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""The checks of tools/ci on input that the repository does not have today."""
import datetime as dt
import io
import json
import pathlib
import socket
import subprocess
import sys
import threading
import types
import unittest
import urllib.error
import urllib.request
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "framework"))
from python_programs import ROOT, InAFolder, load, said  # the folder is known only now


class Proofs(InAFolder):
    proofs = load("tools/ci/check-proof-coverage.py")

    def test_every_kind_of_table_row_has_its_theorem(self):
        self.write("lib/dot/data/commands.txt", """\
cmd|theme set|theme|write
cmd|theme plan||read
dom|theme|@theme
obj|theme font|
flag|theme set|json
run|sync|x
leg|old sync|x
alias|gone|removed
alias|up|shortcut
""")

        commands = self.proofs.command_features(self.dir)
        self.assertEqual(commands, {
            "command: theme set": "command_runs_its_handler", "command: theme plan": "planned_command_runs_nothing",
            "domain: theme": "dispatch_domain", "object: theme font": "unknown_verb_runs_nothing",
            "option: theme set --json": "command_runs_its_handler", "spelling: sync": "commands_are_sound",
            "old spelling: old sync": "commands_are_sound", "old name: gone": "removed_name_runs_nothing",
            "old name: up": "shortcut_is_its_target"})
        for feature, theorem in (("command: theme set", "command_runs_its_handler"),
                                 ("matrix: dot theme set tokyo", "command_runs_its_handler"),
                                 ("matrix: dot theme wash", "unknown_verb_goes_to_the_plugin"),
                                 ("matrix: dot theme", "dispatch_domain"),
                                 ("matrix: dot version", "help_and_version_only_show"),
                                 ("matrix: dot wash", None), ("file: x", None)):
            self.assertEqual(self.proofs.routing_of(feature, commands), theorem, feature)


class Breakage(InAFolder):
    breakage = load("tools/ci/check-breakage.py")
    schema = load("tools/ci/breakage_schema.py")

    def test_a_removed_plugin_is_a_break(self):
        self.write("old/plugins/top/dot-plugin.toml", "")
        self.assertEqual(self.breakage.check_manifests(self.dir / "old", self.dir / "new"),
                         ["manifest removed: plugins/top/dot-plugin.toml"])

    def test_the_last_release_is_the_nearest_tag(self):
        with mock.patch.object(self.breakage, "git_out", return_value=b"v1.2.3\n") as git:
            self.assertEqual(self.breakage.latest_tag(self.dir), "v1.2.3")
        git.assert_called_once_with(self.dir, "describe", "--tags", "--abbrev=0", "--match", "v*")

    def test_a_base_without_flags_or_go_promised_nothing(self):
        self.assertEqual(self.breakage.family(self.dir), set())
        self.assertEqual(self.breakage.check_go(self.dir, ROOT), [])

    def test_go_that_does_not_build_is_no_verdict(self):
        failed = subprocess.CompletedProcess([], 1, "", "syntax error\n")
        with mock.patch.object(self.breakage.subprocess, "run", return_value=failed), \
                self.assertRaisesRegex(self.breakage.CannotTell, "cannot read the Go packages: syntax error"):
            self.breakage.go_exports(self.dir)

    def test_no_verdict_is_status_two(self):
        with mock.patch.multiple(self.breakage, unpack_base=mock.DEFAULT, check_manifests=lambda *_: [],
                                 check_schemas=lambda *_: [],
                                 check_go=mock.Mock(side_effect=self.breakage.CannotTell("no Go"))), \
                mock.patch.object(self.breakage.shutil, "which", return_value="/bin/go"):
            self.assertEqual(said(self.breakage.main, ["--base", "v1"]), (2, "breakage: no Go\n"))

    def test_changed_conditions_are_a_break(self):
        old, new = {"oneOf": [{"type": "string"}]}, {"oneOf": [{"type": "null"}]}
        self.assertEqual(list(self.schema.node_breaks(old, new)), ["its conditions (oneOf, allOf, if) changed"])

    def test_a_schema_inside_itself_ends(self):
        def tree(leaf):
            node = {"type": "object", "properties": {"next": {"$ref": "#/$defs/tree"}, "leaf": {"type": leaf}}}
            return {"$ref": "#/$defs/tree", "$defs": {"tree": node}}

        found = list(self.schema.schema_breaks(tree("string"), tree("null"), "x-tree.v1.schema.json"))
        self.assertEqual(found, ["leaf: type changed from string to null"])


class Egress(unittest.TestCase):
    egress = load("tools/ci/egress_record.py")

    def test_a_call_over_ipv6_is_noted(self):
        recorder = self.egress.Recorder()
        address = bytes.fromhex("20010db8000000000000000000000001")
        packet = b"\x60" + bytes(5) + bytes([6]) + bytes(1) + bytes(16) + address  # the header: next is TCP
        packet += (40000).to_bytes(2, "big") + (443).to_bytes(2, "big") + bytes(9) + b"\x02"
        recorder.packet(packet)
        self.assertEqual([host for host in recorder.hosts()], ["2001:db8::1:443"])

    def test_a_resolver_kept_in_run_is_made_again_there(self):
        conf = mock.Mock(is_relative_to=lambda folder: folder == "/run")
        with mock.patch.multiple(self.egress, run=mock.DEFAULT, subprocess=mock.DEFAULT, pathlib=mock.DEFAULT) as stand_in:
            stand_in["pathlib"].Path.return_value.resolve.return_value = conf
            self.egress.isolate()
        conf.write_text.assert_called_once_with("nameserver 127.0.0.1\n")
        self.assertEqual(stand_in["run"].call_args.args, ("mount", "-t", "tmpfs", "tmpfs", "/run"))

    def test_a_resolver_elsewhere_is_covered_by_one_in_run(self):
        conf, ours = mock.MagicMock(is_relative_to=lambda folder: False), mock.MagicMock()
        conf.__str__.return_value, ours.__str__.return_value = "/etc/resolv.conf", "/run/resolv.conf"
        with mock.patch.multiple(self.egress, run=mock.DEFAULT, subprocess=mock.DEFAULT, pathlib=mock.DEFAULT) as stand_in:
            stand_in["pathlib"].Path.side_effect = lambda name: ours if name.startswith("/run") else mock.Mock(resolve=lambda: conf)
            self.egress.isolate()
        ours.write_text.assert_called_once_with("nameserver 127.0.0.1\n")
        self.assertEqual(stand_in["run"].call_args.args, ("mount", "--bind", "/run/resolv.conf", "/etc/resolv.conf"))

    def test_a_command_that_failed_is_no_clean_record(self):
        with mock.patch.multiple(self.egress, isolate=mock.DEFAULT, start=mock.DEFAULT), \
                mock.patch.object(self.egress.time, "sleep"), \
                mock.patch.object(sys, "argv", ["egress", "false"]):
            self.assertEqual(said(self.egress.main), (1, "egress: none\negress: the command exited 1\n"))


class Readme(unittest.TestCase):
    toolchain = load("tools/ci/check-readme-toolchain.py")
    template = load("tools/ci/check-readme-template.py")

    def test_every_missing_floor_is_named(self):
        tool = next(iter(self.toolchain.README_FLOORS))
        findings = self.toolchain.floor_findings("", {tool: "1.2"})
        self.assertTrue(findings[0].startswith(f"README states no {tool} floor where /"), findings[0])
        others = [f"docs/MINIMUM-TOOLCHAIN.md has no {other} floor" for other in self.toolchain.README_FLOORS if other != tool]
        self.assertEqual([f for f in findings if f.startswith("docs/")], others)
        self.assertEqual(self.toolchain.pin_findings("", {}), ["ci.yml pins no CHEZMOI_VERSION"])
        self.assertEqual(self.toolchain.platform_findings("", ""), ["README Requirements has no Platforms row"])

    def test_a_long_readme_is_refused(self):
        limit = self.template.MAX_LINES
        self.assertEqual(self.template.quick_start_findings("\n" * limit), [])
        self.assertEqual(self.template.quick_start_findings("\n" * (limit + 1)),
                         [f"README.md is {limit + 1} lines; it must be {limit} lines or fewer (P1.38)"])

    def test_a_readme_without_its_heading_is_refused(self):
        self.assertEqual(self.template.findings_for("# dot\n", ""), ['centred project <h1 align="center"> missing'])
        self.assertEqual(self.template.documentation_findings("# dot\n"), [])


class Lists(InAFolder):
    """Checks that read one list, table or log."""

    def test_open_pull_requests_come_from_gh(self):
        funnel = load("tools/ci/check-release-funnel.py")
        answer = subprocess.CompletedProcess([], 0, '[{"number": 7}]', "")
        with mock.patch.object(funnel.subprocess, "run", return_value=answer) as gh:
            self.assertEqual(funnel.load_open_prs(None, "me/it"), [{"number": 7}])
        self.assertEqual(gh.call_args.args[0][-2:], ["-R", "me/it"])
        self.assertEqual(gh.call_args.args[0][:5], ["gh", "pr", "list", "--state", "open"])

    def test_a_suite_whose_status_is_lost_over_two_lines(self):
        suite = load("tools/ci/check-suite-exit-codes.py")
        step = self.write("w/a.yml", "run: ./test_runner.sh \\\n  || true\nlast \\")
        self.assertEqual(list(suite.violations(step)), [f"{step}:1: run: ./test_runner.sh    || true"])
        self.assertEqual(list(suite.logical_lines("a \\\nb \\")), [(1, "a  b ")])
        self.assertEqual(said(suite.main, ["check", "a", "b"])[0], 2)
        self.assertEqual(said(suite.main, ["check", str(self.dir / "none")]),
                         (2, f"check-suite-exit-codes: no directory {self.dir / 'none'}\n"))

    def test_a_changelog_is_a_file_with_its_title(self):
        changelog = load("tools/ci/check-changelog.py")
        self.assertEqual(changelog.check_changelog(self.dir / "none"), [f"missing changelog: {self.dir / 'none'}"])
        path = self.write("CHANGELOG.md", "# Changes\n\n## [Unreleased]\n\n## [1.2.3] - 2026-01-01\n\n[1.2.3]: https://example.invalid\n")
        self.assertEqual(changelog.check_changelog(path), ["line 1: expected '# Changelog'"])

    def test_an_unknown_lockfile_is_refused(self):
        dependencies = load("tools/ci/check-dependency-baseline.py")
        self.assertEqual(dependencies.count_lockfile(self.write("other.lock", "x")), 0)
        self.assertEqual(dependencies.load_baseline(self.dir / "none"), {})
        with mock.patch.multiple(dependencies, tracked_lockfiles=lambda _: ["other.lock"], inventory_errors=lambda _: []):
            status, text = said(dependencies.main, ["--repo", str(self.dir)])
        self.assertEqual(status, 1)
        self.assertIn("other.lock: unrecorded lockfile (0 packages)", text)

    def test_the_flake_report_goes_to_the_summary_too(self):
        flakes = load("tools/ci/flake-report.py")
        self.assertEqual(flakes.quarantined(self.dir / "none"), set())
        log, summary = self.write("1.log", "Total tests run: 3\n"), self.write("summary.md", "before\n")
        argv = ["flakes", str(log), "--summary", str(summary), "--quarantine", str(self.dir / "none")]
        with mock.patch.object(sys, "argv", argv):
            self.assertEqual(said(flakes.main), (0, "no test file failed in any of 1 runs\n"))
        self.assertEqual(summary.read_text(), "before\n## Flake report\n\n- no test file failed in any of 1 runs\n")

    def test_a_script_that_is_no_text_imports_nothing(self):
        imports = load("tools/ci/check-plugin-imports.py")
        path = self.write("plugins/x/dot-x", "")
        path.write_bytes(b"\xff\xfe")
        with mock.patch.object(imports, "shell_files", return_value=[path]):
            self.assertEqual(imports.edges(self.dir), [])

    def test_an_expiry_that_is_no_date_is_refused(self):
        quarantine = load("tools/ci/check-quarantine.py")
        found = quarantine.entry_problems(["test_a.sh", "me", "soon", "why"], {"test_a.sh"}, dt.date(2026, 1, 1))
        self.assertEqual(found, ["test_a.sh: expiry 'soon' is not a YYYY-MM-DD date"])

    def test_a_literal_source_name_loses_its_mark(self):
        targets = load("tools/ci/check-dropped-targets.py")
        self.assertEqual(targets.target_name("literal_dot_x.tmpl", True), "dot_x")
        self.assertEqual(targets.target_name("private_dot_x.tmpl", True), ".x")

    def test_a_plan_without_its_date_is_refused(self):
        plan = load("tools/ci/check-implementation-plan.py")
        path = self.write("plan.md", "")
        self.assertIn(f"{path}: no 'As of' date", plan.problems(path, dt.date(2026, 1, 1)))

    def test_a_command_may_end_with_the_file(self):
        bench = load("tools/ci/check-bench-validity.py")
        self.assertEqual([(n, " ".join(c.split())) for n, c in bench.commands("a\nb |")], [(1, "a"), (2, "b |")])

    def test_a_rendered_file_is_known_by_name(self):
        matrix = load("tools/ci/feature-matrix.py")
        self.assertEqual(matrix.kind_of("a/fonts.conf", b""), "xml")
        self.assertEqual(matrix.kind_of("a/x", b"#!/usr/bin/env fish\n"), "fish")
        self.assertIsNone(matrix.Checker().problem("a/x.md", b"text"))

    def test_the_offline_source_leaves_the_downloads_out(self):
        matrix = load("tools/ci/feature-matrix.py")
        self.write("repo/defaults/a", "")
        self.write("repo/defaults/.chezmoiexternal.toml", "")
        self.write("repo/lib/b", "")
        source = matrix.offline_source(self.dir / "repo", self.dir / "copy")
        self.assertEqual(sorted(p.name for p in source.iterdir()), ["a"])
        self.assertEqual((self.dir / "copy/lib").readlink(), self.dir / "repo/lib")

    def test_a_stale_command_table_is_named(self):
        table = load("tools/ci/cli_command_table.py")
        with mock.patch.object(table, "expected", return_value={"lib/table.txt": "new\n"}):
            status, text = said(table.main, ["--check", "--root", str(self.dir)])
        self.assertEqual((status, text), (1, "FAIL: lib/table.txt is stale; run tools/ci/cli_command_table.py\n"))

    def test_the_repositories_that_cannot_be_asked_are_no_answer(self):
        family = load("tools/release/check-family-files.py")

        def refusing(code):
            error = urllib.error.HTTPError("https://example.invalid", code, "no", None, io.BytesIO())
            self.addCleanup(error.close)

            def published(*_):
                raise error
            return mock.patch.object(family, "published", published)

        with refusing(404):
            self.assertEqual(family.shared("api"), [])
        with refusing(500), self.assertRaises(urllib.error.HTTPError):
            family.shared("api")


class Transcripts(unittest.TestCase):
    diff = load("tools/ci/diff-cli-transcripts.py")

    class Windows(pathlib.PureWindowsPath):
        """A path on a computer that has Git's bash in its second folder."""

        def is_file(self):
            return self == type(self)(r"C:\Program Files\Git\usr\bin\bash.exe")

        def resolve(self):
            return self

    def test_windows_has_its_own_bash_and_paths(self):
        with mock.patch.multiple(self.diff, Path=self.Windows, os=types.SimpleNamespace(name="nt", environ={})):
            self.assertEqual(self.diff.bash(), r"C:\Program Files\Git\usr\bin\bash.exe")
        self.assertEqual(self.diff.spellings(self.Windows(r"D:\a\repo")), {r"D:\a\repo", "D:/a/repo", "/d/a/repo"})
        self.assertEqual(self.diff.entry(pathlib.Path("/r"), "pwsh")[-2:], ["-File", "/r/bin/dot.ps1"])

    def answer(self, words, **how):
        with mock.patch.object(self.diff.subprocess, "run", **how):
            return self.diff.run_case(ROOT, words, "bash")

    def test_no_answer_and_no_json_are_answers_too(self):
        late = subprocess.TimeoutExpired("dot", 90)
        self.assertEqual(self.answer(["x"], side_effect=late)["rc"], "no answer in 90 s")
        text = subprocess.CompletedProcess([], 1, b"no JSON", b"")
        answer = self.answer(["x", "--json"], return_value=text)
        self.assertEqual((answer["rc"], "json" in answer), (1, False))

    def test_only_a_whole_path_is_taken_out(self):
        text = "/repo/bin/dot: '/repo' (top/report.v1) /repo-old x/repo file:///repo/a"
        self.assertEqual(self.diff.normalise(text, {"/repo": "<REPO>"}),
                         "<REPO>/bin/dot: '<REPO>' (top/report.v1) /repo-old x/repo file://<REPO>/a")

    def test_an_entry_for_each_shell_is_one_shape(self):
        two, one = ({s: {"ms": "number"} for s in names} for names in (("zsh", "fish"), ("bash",)))
        self.assertTrue(self.diff.same_shape(two, one))
        self.assertFalse(self.diff.same_shape(two, {"bash": {"s": "number"}}))


class ReleaseStandIn(InAFolder):
    release = load("tools/ci/release-stand-in.py")

    def ask(self, url: str) -> tuple[int, str, bytes]:
        try:
            with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(url, timeout=10) as answer:
                return answer.status, answer.headers["Content-Type"], answer.read()
        except urllib.error.HTTPError as err:
            with err:
                return err.code, err.headers["Content-Type"], err.read()

    def test_it_answers_as_github_would(self):
        archive = self.write("dot-1.2.3.tar.gz", "the archive")
        server = self.release.server("1.2.3", archive)
        base = self.release.address(server)
        thread = threading.Thread(target=server.serve_forever)
        with mock.patch.object(sys, "stderr", io.StringIO()):
            thread.start()
            self.addCleanup(server.server_close)
            try:
                listed = [self.ask(f"{base}/releases{path}") for path in ("", "/latest", "/tags/v1.2.3")]
                missing = self.ask(f"{base}/releases/tags/v9.9.9")
                asset = json.loads(listed[1][2])["assets"][0]
                archive_said = self.ask(asset["browser_download_url"])
                head = self.ask(urllib.request.Request(f"{base}/releases/latest", method="HEAD"))
                with socket.create_connection(server.server_address) as plain, plain.makefile("rwb") as wire:
                    wire.write(b"HEAD /nothing HTTP/1.0\r\n\r\n")
                    wire.flush()
                    head_sent = wire.read()
            finally:
                server.shutdown()
                thread.join(10)
        self.assertEqual([(status, kind) for status, kind, _ in listed], [(200, "application/json")] * 3)
        self.assertEqual(json.loads(listed[0][2]), [json.loads(listed[1][2])])
        self.assertEqual(listed[1], listed[2])
        self.assertEqual(json.loads(listed[1][2])["tag_name"], "v1.2.3")
        self.assertEqual(asset["digest"], "sha256:" + self.release.hashlib.sha256(b"the archive").hexdigest())
        self.assertEqual(archive_said, (200, "application/gzip", b"the archive"))
        self.assertEqual(missing, (404, "text/plain", b"not found\n"))
        self.assertEqual(head, (200, "application/json", b""))
        self.assertEqual(head_sent[-4:], b"\r\n\r\n", "HEAD sends no body")

    def test_it_says_where_it_listens(self):
        self.assertEqual(said(self.release.main, ["1.2.3"]), (2, "usage: release-stand-in.py VERSION FILE\n"))
        archive = self.write("dot-1.2.3.tar.gz", "")
        with mock.patch.object(self.release.ThreadingHTTPServer, "serve_forever", lambda server: server.server_close()):
            status, text = said(self.release.main, ["1.2.3", str(archive)])
        self.assertEqual(status, 0)
        self.assertRegex(text, r"^http://127\.0\.0\.1:\d+\n$")


if __name__ == "__main__":
    unittest.main()
