# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Generators, theme programs and reports on input we do not have today."""
import contextlib
import io
import os
import pathlib
import plistlib
import runpy
import sys
import types
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "framework"))
from python_programs import ROOT, InAFolder, load, said  # the folder is known only now


class Generators(InAFolder):
    def test_two_commands_never_share_a_cmdlet(self):
        cmdlets = load("tools/docs/gen_cmdlets.py")
        self.assertFalse(cmdlets.built({}, {"verb": "set"}))
        self.assertTrue(cmdlets.built({}, {"verb": "set", "legacy": "theme set"}))
        entry = {"name": "Set-DotKey", "base": "secret key", "runs": {}, "effect": "read"}
        cmdlets.add(entry, {"verb": "set", "summary": "x", "effect": "write"})
        status, _ = said(cmdlets.add, entry, {"verb": "apply", "summary": "x", "effect": "write"})
        self.assertEqual(status, "Set-DotKey: secret key apply collides with ['set'] (ADR-020 N11)")

    def test_the_cmdlets_are_written_where_they_are_asked_for(self):
        cmdlets = load("tools/docs/gen_cmdlets.py")
        with mock.patch.object(cmdlets, "module", return_value="functions\n"):
            self.assertEqual(cmdlets.main(["--root", str(self.dir)]), 0)
            self.assertEqual((self.dir / cmdlets.MODULE).read_text(), "functions\n")
            self.assertEqual(cmdlets.main(["--root", str(self.dir), "--check"]), 0)

    def test_the_completions_go_to_their_own_folders(self):
        completions = load("tools/docs/gen_completions.py")
        targets = {"zsh": (pathlib.Path("share/zsh/_dot"), lambda _: "zsh\n")}
        with mock.patch.multiple(completions, load=mock.DEFAULT, TARGETS=targets):
            self.assertEqual(completions.main(["--root", str(self.dir)]), 0)
        self.assertEqual((self.dir / "share/zsh/_dot").read_text(), "zsh\n")

    def test_a_setting_is_public_or_internal(self):
        settings = load("tools/docs/gen_settings.py")
        both = settings.Settings.__new__(settings.Settings)
        both.public, both.internal = {"DOT_X": {}}, {"DOT_X"}
        both.code = types.SimpleNamespace(readers={"DOT_X": {"bin/dot"}})
        with mock.patch.object(settings.Settings, "default_problems", return_value=[]):
            self.assertEqual(both.variable_problems(), [f"DOT_X is both a setting and internal in {settings.REGISTER}"])

    def test_a_tree_without_go_has_no_go_reference(self):
        reference = load("tools/docs/gen_api_reference.py")
        self.assertEqual(reference._extract_go_api(self.dir), [])

    def test_a_manual_page_says_what_runs_a_command(self):
        pages = load("tools/docs/gen_manpages.py")
        for route, words in (("@theme set", r"Runs \fBdot\-theme set\fR, the plugin's entry."),
                             ("sync", r"Runs \fBdot sync\fR until the domain is extracted."),
                             ("", "Planned; not built yet.")):
            text = "\n".join(pages.command_lines(["cmd", "x", route, "read", "Says x"], []))
            self.assertIn(f"Says x. Effect: read. {words}", text)

    def test_a_page_without_its_block_is_named(self):
        windows, gates = load("tools/docs/gen_windows_parity.py"), load("tools/docs/gen_ci_gates.py")
        self.write(windows.TARGET, "no block\n")
        self.write(gates.TARGET, "no block\n")
        table = types.SimpleNamespace(problems=list)
        with mock.patch.multiple(windows, Table=lambda _: table, render=lambda _: ""), \
                mock.patch.object(sys, "argv", ["parity", "--root", str(self.dir)]):
            status, text = said(windows.main)
        self.assertEqual(status, 1)
        self.assertIn(f"{windows.TARGET} has no {windows.BEGIN} ... {windows.END} block", text)
        with mock.patch.multiple(gates, build=lambda _: ([], []), table=lambda _: ""), \
                mock.patch.object(sys, "argv", ["gates", "--root", str(self.dir)]):
            self.assertEqual(said(gates.main), (
                1, f"gen_ci_gates: {gates.TARGET} has no {gates.BEGIN} ... {gates.END} block\n"))
        self.assertEqual((self.dir / gates.TARGET).read_text(), "no block\n")
        self.assertEqual(gates.jobs("name: x\n"), [])

    def test_the_ecosystem_page_needs_its_block(self):
        ecosystem = load("tools/docs/gen_ecosystem.py")
        source = pathlib.Path("ecosystem.toml")
        want = f"{ecosystem.TARGET} has no {ecosystem.begin(source)} ... {ecosystem.END} block"
        self.assertEqual(ecosystem.put("no block", source, "new"), ("no block", [want]))


class Roster(InAFolder):
    roster = load("tools/docs/gen_roster.py")

    def refused(self, toml: str) -> str:
        self.write(self.roster.ROSTER, toml)
        self.write(self.roster.PINS, "")
        with self.assertRaises(ValueError) as caught:
            self.roster.load(self.dir)
        return str(caught.exception).removeprefix(f"{self.roster.ROSTER}: ")

    def test_an_invalid_roster_is_refused(self):
        self.assertEqual(self.refused('schema = "ai/roster.v0"\n'), "schema must be ai/roster.v1")
        head = 'schema = "ai/roster.v1"\n[[tool]]\nname = "x"\n'
        self.assertTrue(self.refused(head).startswith("x lacks "))
        whole = head + "".join(f'{key} = "none"\n' for key in self.roster.REQUIRED if key != "name")
        self.assertEqual(self.refused(whole), "x has unknown group none")

    def test_a_marker_must_be_one_we_know(self):
        with self.assertRaisesRegex(ValueError, "unknown roster marker kind: colour"):
            self.roster.marked_line("colour", "", [], [], [])
        with self.assertRaisesRegex(ValueError, "a.toml: no `# roster:` marker"):
            self.roster.rewrite_marked("values = []\n", [], pathlib.Path("a.toml"), [], [])


class ManualSite(InAFolder):
    site = load("tools/docs/build-manual-site.py")

    def test_the_manual_starts_at_its_own_address(self):
        for page, url in (("manual/index.md", "/manual/"), ("manual/a/b.md", "/manual/a/b/"), ("other.md", None)):
            self.assertEqual(self.site.manual_url(pathlib.PurePosixPath(page)), url)

    def test_a_site_with_a_fault_is_not_built(self):
        self.write("docs/index.md", "no front matter\n")
        with mock.patch.multiple(self.site, parse_toc=lambda _: [], build_pages=lambda *_: 3):
            self.assertEqual(said(self.site.prepare_site, self.dir / "docs", self.dir / "out"), (3, ""))
        with mock.patch.multiple(self.site, parse_toc=lambda _: [], build_pages=lambda *_: 0):
            self.assertEqual(said(self.site.prepare_site, self.dir / "docs", self.dir / "out"),
                             (1, "site: docs/index.md needs landing front matter\n"))


class Themes(InAFolder):
    def test_a_palette_file_is_judged_or_refused(self):
        audit = load("plugins/theme/libexec/audit-palettes.py")
        for text, why in (("themes = 1\n", "catalog does not contain a [themes] table"),
                          ("[themes.a]\n", "unknown theme: b"), ("no toml", "Expected '=' after a key")):
            path = self.write("themes.toml", text)
            with mock.patch.object(sys, "argv", ["audit", str(path), "--theme", "b"]):
                status, out = said(audit.main)
            self.assertEqual(status, 2, text)
            self.assertIn(why, out)

    def test_only_the_named_theme_is_judged(self):
        audit = load("plugins/theme/libexec/audit-palettes.py")
        catalog = ROOT / "defaults/.theme-manifest/themes.toml"
        _, second, *_ = [theme["theme"] for theme in audit.build_report(catalog, None)["results"]]
        self.assertEqual([theme["theme"] for theme in audit.build_report(catalog, second)["results"]], [second])

    def test_the_machine_decides_over_the_defaults(self):
        themes = load("plugins/theme/libexec/sync-ai-cli-themes.py")
        defaults = self.write("defaults.toml", '[features]\nai_theme_sync = true\n[features.ai_theme_providers]\na = true\nb = true\n')
        machine = self.write("machine.toml", '[data.features]\nai_theme_sync = false\n[data.features.ai_theme_providers]\nb = false\nc = "yes"\n')
        self.assertEqual(themes.feature_policy(defaults, machine), (False, {"a": True, "b": False}))
        self.assertEqual(themes.feature_policy(defaults, None), (True, {"a": True, "b": True}))
        odd = self.write("odd.toml", "features = 1\n[data]\nfeatures = 2\n")
        broken = self.write("broken.toml", "no toml")
        self.assertEqual(themes.feature_policy(odd, odd), (True, {}))
        self.assertEqual(themes.feature_policy(broken, broken), (True, {}))

    def test_a_section_without_a_theme_gets_one(self):
        themes = load("plugins/theme/libexec/sync-ai-cli-themes.py")
        path = self.write("config.toml", '# mine\n[tui]\nnotifications = true\n[mcp]\ntheme = "x"\n')
        self.assertEqual(themes.set_codex_theme(path, path).status, "updated")
        self.assertEqual(path.read_text(), '# mine\n[tui]\ntheme = "dotfiles"\nnotifications = true\n[mcp]\ntheme = "x"\n')

    def test_a_program_without_settings_is_not_installed(self):
        themes = load("plugins/theme/libexec/sync-ai-cli-themes.py")
        theme = self.write("dotfiles.tmTheme", "x")
        self.assertEqual(themes.set_codex_theme(self.dir / "none.toml", theme).status, "not_installed")

    def test_a_folder_that_cannot_be_flushed_keeps_the_new_file(self):
        themes = load("plugins/theme/libexec/sync-ai-cli-themes.py")
        path = self.write("config.toml", "old\n")
        real = os.open

        def no_folders(name, *rest, **named):
            if pathlib.Path(name).is_dir():
                raise OSError("a folder cannot be opened here")
            return real(name, *rest, **named)

        with mock.patch.object(themes.os, "open", no_folders):
            themes.atomic_text(path, "new\n", expected_hash=themes.content_hash(path))
        self.assertEqual((path.read_text(), [p.name for p in self.dir.iterdir()]), ("new\n", ["config.toml"]))

    def test_the_sessions_of_the_apple_theme_are_written(self):
        apple = load("plugins/theme/libexec/apple.py")
        data = self.write("defaults/.chezmoidata/apple.toml", "old\n")
        with mock.patch.object(apple, "__file__", str(self.dir / "plugins/theme/libexec/apple.py")):
            self.assertEqual(said(apple.main, []), (1, "apple.toml: stale\n"))
            self.assertEqual(said(apple.main, ["--write-data"]), (0, f"wrote {data.resolve()}\n"))
            self.assertEqual(said(apple.main, []), (0, "apple.toml: up to date\n"))

    def test_a_colour_no_screen_has_becomes_a_grey(self):
        extract = load("plugins/theme/libexec/extract-theme.py")
        lightness, a, b = extract._fit_lab_to_srgb((0.0, 128.0, 0.0))
        self.assertLess(max(abs(lightness), abs(a), abs(b)), 0.5)
        self.assertGreater(extract.lab_chroma(*extract._fit_lab_to_srgb((50.0, 30.0, 0.0))), 28)

    def test_a_theme_without_its_tables_is_left_alone(self):
        contrast = load("plugins/theme/libexec/aaa.py")
        self.assertEqual(contrast._changes({"themes": {"a": 1, "b": {"term": {}}}}), {})
        colours = {"primary": "#ffffff"}
        contrast._secondary_container(colours, True)
        self.assertEqual(colours, {"primary": "#ffffff"})


class Wallpaper(InAFolder):
    STORE = "Library/Application Support/com.apple.wallpaper/Store/Index.plist"

    def change(self, data) -> dict:
        path = self.dir / self.STORE
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(plistlib.dumps(data, fmt=plistlib.FMT_BINARY))
        self.run_it()
        return plistlib.loads(path.read_bytes())

    def run_it(self):
        with mock.patch.dict(os.environ, HOME=str(self.dir)), \
                mock.patch.object(sys, "argv", ["store", str(self.dir / "new.heic")]):
            return said(runpy.run_path, str(ROOT / "plugins/theme/libexec/macos-wallpaper-store.py"))

    def test_entries_of_another_shape_are_kept(self):
        data = {"A": {"Desktop": {"Content": 1}}, "B": {"Desktop": {"Content": {"Choices": []}}},
                "C": {"Linked": {"Content": {"Choices": ["text"]}}}}
        self.assertEqual(self.change(data), data)

    def test_a_store_that_cannot_be_copied_is_still_changed(self):
        (self.dir / f"{self.STORE}.dot-bak").mkdir(parents=True)
        after = self.change({"Desktop": {"Content": {"Choices": [{"Provider": "old"}]}}})
        self.assertEqual(after["Desktop"]["Content"]["Choices"][0]["Provider"], "com.apple.wallpaper.choice.image")


class Servers(unittest.TestCase):
    tools = load("plugins/mcp/libexec/mcp-tools.py")

    def asked(self, script: str, times: int = 1) -> str:
        client = self.tools.Client([sys.executable, "-c", script], {})
        try:
            with self.assertRaises(self.tools.ServerError) as caught:
                for _ in range(times):
                    client.ask("tools/list", {})
            return str(caught.exception)
        finally:
            client.close()
            client.process.stdout.close()

    def test_a_server_that_does_not_answer_is_named(self):
        with mock.patch.object(self.tools, "TIMEOUT", 0.2):
            self.assertEqual(self.asked("import time; time.sleep(30)"), "no answer to tools/list")
        self.assertEqual(self.asked("input()"), "it exited before answering tools/list")
        self.assertEqual(self.asked("input(); print('{\"id\": 1, \"error\": \"no\"}')"), "tools/list: no")

    def test_a_server_that_is_gone_takes_no_question(self):
        gone = self.tools.Client([sys.executable, "-c", ""], {})
        gone.process.wait()
        with self.assertRaisesRegex(self.tools.ServerError, "it exited"):
            gone.send({"method": "tools/list"})
        gone.close()
        gone.process.stdout.close()

    def test_a_line_end_hides_nothing(self):
        self.assertEqual([self.tools.hidden(c) for c in "\n\ta\u200b\U000e0100"], [False, False, False, True, True])

    def test_a_check_needs_a_server(self):
        status, text = said(self.tools.main, ["check"])
        self.assertEqual(status, 2)
        self.assertIn("name a --config, or a --server and its command", text)


class Reports(InAFolder):
    def test_a_failed_export_leaves_the_old_one(self):
        export = load("plugins/ai/libexec/gateway_export.py")
        path = self.write("traces.json", "old\n")
        with mock.patch.object(export, "write_traces", side_effect=KeyboardInterrupt), \
                self.assertRaises(KeyboardInterrupt):
            export.write_file([], path)
        self.assertEqual((path.read_text(), len(list(self.dir.iterdir()))), ("old\n", 1))
        with self.assertRaisesRegex(OSError, "is not a file"):
            export.write_file([], self.dir)

    def test_a_percentile_of_few_values_is_one_of_them(self):
        log = self.write("timings.jsonl", '{"label": "mise", "ms": 40, "shell": "zsh"}\n')
        with mock.patch.object(sys, "argv", ["by_tool", str(log)]), contextlib.redirect_stdout(io.StringIO()) as out:
            report = runpy.run_path(str(ROOT / "plugins/doctor/libexec/perf/by_tool.py"))
        self.assertEqual(out.getvalue().splitlines()[-1].split(),
                         ["mise", "1", "40ms", "40ms", "40ms", "40ms", "40ms", "zsh"])
        self.assertEqual([report["percentile"](values, 50) for values in ([], [7], [1, 2, 9], [1, 2])], [0, 7, 2, 1.5])
        self.assertEqual(report["percentile"]([1, 2], 100), 2)

    def test_a_helper_that_is_not_installed_ends_its_child(self):
        vibe = load("defaults/dot_claude/skills/vibe/tools/vibe_delegate.py")

        def ended(status):
            raise SystemExit(status)

        with mock.patch.object(vibe.pty, "fork", return_value=(0, -1)), mock.patch.object(vibe.os, "_exit", ended):
            self.assertEqual(said(vibe.run, 1.0, ["no-such-program-anywhere"])[0], 127)


class NewProject(unittest.TestCase):
    def test_a_new_python_project_passes_its_own_test(self):
        project = ROOT / "templates/projects/python"
        test = runpy.run_path(str(project / "tests/test_basic.py"))
        self.assertIsNone(test["test_a_new_project_runs_its_tests"]())
        package = runpy.run_path(str(project / "src/__PROJECT_NAME__/__init__.py"))
        self.assertEqual(package["__doc__"], "__PROJECT_NAME__ package.")


if __name__ == "__main__":
    unittest.main()
