#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""tools/ci/check-cli-contract.py passes the repository and fails each planted violation."""
import contextlib
import importlib.util
import io
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[3]
SPEC = importlib.util.spec_from_file_location("cli_contract", ROOT / "tools/ci/check-cli-contract.py")
lint_mod = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lint_mod)

# Only the check against the JSON schema needs a package: without it, its tests
# are skipped and the rest of the lint runs as it does in CI.
CHECK_SCHEMA = lint_mod.check_schema
HAS_JSONSCHEMA = importlib.util.find_spec("jsonschema") is not None
needs_jsonschema = unittest.skipUnless(HAS_JSONSCHEMA, "jsonschema is not installed")
if not HAS_JSONSCHEMA:
    lint_mod.check_schema = lambda name, manifest, schema: []

# Keeps the runtime rules: -V and --version print the version, -v alone warns
# and prints it, -v before a command passes on, an unknown command exits 127.
GOOD_DOT = """#!/bin/sh
case "$1" in
  -V|--version) echo "dot 0.2.537" ;;
  -v) [ -n "$2" ] && shift && exec "$0" "$@"; echo "use -V" >&2; echo "dot 0.2.537" ;;
  *) echo "Unknown command: $1" >&2; exit 127 ;;
esac
"""
# Behaves like bin/dot before N0.3: no -V, -v is the version, unknown exits 1.
OLD_DOT = """#!/bin/sh
case "$1" in
  -v|--version) echo "dot 0.2.536" ;;
  *) echo "Unknown command: $1" >&2; exit 1 ;;
esac
"""


class Fixture(unittest.TestCase):
    """A copy of the inputs the lint reads, edited per test."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        for rel in ("schemas/cli", "plugins"):
            shutil.copytree(ROOT / rel, self.tmp / rel)
        for rel in ("lib/dot/data/routes.txt", "lib/dot/data/commands.txt", "lib/dot/data/commands.json", "lib/dot/data/groups.txt", "defaults/.chezmoidata.toml", "tools/ci/cli-contract-baseline.txt", "tools/ci/cli-json-baseline.txt"):
            (self.tmp / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / rel, self.tmp / rel)
        self.dot = self.fake_dot(GOOD_DOT)

    def fake_dot(self, body):
        path = self.tmp / "dot"
        path.write_text(body)
        os.chmod(path, 0o755)
        return path

    def manifest(self, domain):
        return self.tmp / "plugins" / domain / "dot-plugin.toml"

    def edit(self, domain, old, new):
        path = self.manifest(domain)
        text = path.read_text()
        self.assertIn(old, text, f"fixture text not found in {domain}")
        path.write_text(text.replace(old, new, 1))

    def append(self, domain, toml):
        path = self.manifest(domain)
        path.write_text(path.read_text() + "\n" + textwrap.dedent(toml))

    def errors(self):
        return lint_mod.lint(self.tmp, self.dot)

    def assert_refused(self, fragment):
        errors = self.errors()
        self.assertTrue(any(fragment in e for e in errors), f"no error containing {fragment!r}: {errors}")


class Passes(Fixture):
    def test_repository_passes_with_the_real_binary(self):
        self.assertEqual(lint_mod.lint(ROOT, ROOT / "bin/dot"), [])

    def test_the_fixture_has_no_errors(self):
        self.assertEqual(self.errors(), [])

    def test_seventeen_manifests_one_per_domain(self):
        manifests, errors = lint_mod.load_manifests(ROOT)
        self.assertEqual(errors, [])
        self.assertEqual(set(manifests), set(lint_mod.load_registries(ROOT)["domains"]))


class Manifests(Fixture):
    @needs_jsonschema
    def test_a_schema_violation_is_refused(self):
        self.edit("mcp", 'default = "list"', 'default = "serve"')
        self.assert_refused("mcp: schema: default")

    def test_directory_must_match_domain(self):
        self.edit("mcp", 'domain = "mcp"', 'domain = "fleet"')
        self.assert_refused("must equal the directory name")

    def test_an_unknown_domain_is_refused(self):
        shutil.copytree(self.tmp / "plugins/mcp", self.tmp / "plugins/proxy")
        self.edit("proxy", 'name = "mcp"\ndomain = "mcp"', 'name = "proxy"\ndomain = "proxy"')
        self.assert_refused("proxy: not a domain")

    def test_an_unapproved_verb_is_refused(self):
        self.edit("mcp", 'verb = "check"', 'verb = "doctor"')
        self.assert_refused("'doctor' is not an approved verb")

    def test_object_must_be_declared(self):
        self.append("mcp", '[[commands]]\nobject = "server"\nverb = "list"\neffect = "read"\nsummary = "x"\n')
        self.assert_refused("object 'server' is not declared")

    def test_object_must_not_be_a_verb(self):
        self.append("mcp", '[[objects]]\nname = "check"\nsummary = "x"\ndefault = "show"\n')
        self.assert_refused("object 'check' is a verb")

    def test_effect_must_match_the_verb_class(self):
        self.edit("mcp", 'verb = "check"\neffect = "read"', 'verb = "check"\neffect = "write"')
        self.assert_refused("does not match the verb's class 'read'")

    def test_uninstall_is_destructive(self):
        self.edit("config", 'verb = "uninstall"\neffect = "destructive"', 'verb = "uninstall"\neffect = "write"')
        self.assert_refused("always confirms")

    def test_only_a_write_command_skips_the_lock(self):
        self.edit("config", 'verb = "uninstall"\neffect = "destructive"',
                  'verb = "uninstall"\neffect = "destructive"\nlock = false')
        self.assert_refused("only a write command can opt out of the domain lock")

    def test_output_id_carries_the_domain(self):
        self.edit("mcp", 'summary = "Configured MCP servers"', 'summary = "x"\noutput = "fleet/list.v1"')
        self.assert_refused("must start with 'mcp/'")

    def flagged(self, *flags):
        body = '[[commands]]\nverb = "show"\neffect = "read"\nsummary = "x"\n'
        for long, short in flags:
            body += f'\n[[commands.flags]]\nlong = "{long}"\n' + (f'short = "{short}"\n' if short else "") + 'summary = "x"\n'
        self.append("mcp", body)

    def test_flag_declared_twice(self):
        self.flagged(("all", "a"), ("every", "a"))
        self.assert_refused("mcp show: flag -a is declared twice")

    def test_family_letter_keeps_its_meaning(self):
        self.flagged(("vendor", "v"))
        self.assert_refused("-v means --verbose family-wide, not --vendor (N9)")

    def test_family_flag_keeps_its_letter(self):
        self.flagged(("yes", "Y"))
        self.assert_refused("--yes is a family flag; its short form is -y, not -Y (N9)")

    def test_local_letter_for_a_family_flag_without_one(self):
        self.flagged(("json", "j"))
        self.assertEqual([e for e in self.errors() if "mcp show" in e and "(N9)" in e], [])

    def test_two_verbs_sharing_a_cmdlet(self):
        self.append("secret", '[[commands]]\nverb = "apply"\neffect = "write"\nsummary = "x"\n')
        self.assert_refused("secret: apply, set would share the Set cmdlet (N11)")

    def test_list_and_show_may_share_get(self):
        self.assertEqual([e for e in self.errors() if "Get cmdlet" in e], [])

    def test_an_expired_deprecation_is_refused(self):
        self.edit("fleet", 'kind = "removed"\nuntil = "0.2.538"', 'kind = "deprecated"\nuntil = "0.2.536"')
        self.assert_refused("deprecated alias 'teleport' expired")


class Aliases(Fixture):
    def test_a_duplicate_alias_is_refused(self):
        self.append("mcp", '[[aliases]]\nname = "teleport"\ntarget = "mcp list"\nkind = "removed"\n')
        self.assert_refused("alias 'teleport' is declared by both")

    def test_alias_shadowing_a_domain(self):
        self.append("mcp", '[[aliases]]\nname = "fleet"\ntarget = "mcp list"\nkind = "removed"\n')
        self.assert_refused("alias 'fleet' shadows a domain")

    def old_word(self, name, kind="removed"):
        self.append("mcp", f'[[aliases]]\nname = "{name}"\ntarget = "mcp list"\nkind = "{kind}"\n')

    def test_an_old_word_belongs_to_its_domain(self):
        self.old_word("tool registry")
        self.assert_refused("mcp: alias 'tool registry' is an old word of another domain")

    def test_an_old_word_is_no_word_of_today(self):
        self.old_word("mcp check")
        self.assert_refused("mcp: alias 'mcp check' shadows a command or object")

    def test_an_old_word_is_no_shortcut(self):
        self.old_word("mcp registry", "shortcut")
        self.assert_refused("mcp: alias 'mcp registry' has two words, so it cannot be a shortcut")

    def test_target_with_unknown_command(self):
        self.edit("fleet", 'target = "fleet push"', 'target = "fleet deploy"')
        self.assert_refused("'deploy' is neither an object nor a command of 'fleet'")

    def test_target_with_unknown_object_verb(self):
        self.edit("secret", 'target = "secret key new"', 'target = "secret key remove"')
        self.assert_refused("'secret key' has no verb 'remove'")

    def test_target_with_unknown_domain(self):
        self.edit("fleet", 'target = "fleet push"', 'target = "host push"')
        self.assert_refused("'host' is neither a domain")

    def test_a_missing_shortcut_is_refused(self):
        self.edit("system", 'name = "update"\ntarget = "system update"\nkind = "shortcut"',
                  'name = "up"\ntarget = "system update"\nkind = "removed"')
        self.assert_refused("shortcut 'update' -> 'system update' is in domains.json but not in the manifest")

    def test_an_undeclared_shortcut_is_refused(self):
        self.edit("fleet", 'kind = "removed"\nuntil = "0.2.538"', 'kind = "shortcut"')
        self.assert_refused("shortcut 'teleport' -> 'fleet push' is not declared in domains.json")

    def test_route_without_a_new_spelling(self):
        routes = self.tmp / "lib/dot/data/routes.txt"
        routes.write_text(routes.read_text() + "frobnicate|meta\n")
        self.assert_refused("route 'frobnicate' has no new spelling")


class Entries(Fixture):
    """A plugin with an [entry] (theme) ships it and keeps no legacy routes (N2)."""

    def test_entry_must_be_named_after_the_domain(self):
        self.edit("theme", 'command = "dot-theme"', 'command = "dot-themes"')
        self.assert_refused("theme: entry command must be 'dot-theme'")

    def test_entry_must_be_executable(self):
        os.chmod(self.tmp / "plugins/theme/dot-theme", 0o644)
        self.assert_refused("theme: entry plugins/theme/dot-theme is missing or not executable")

    def test_entry_must_exist(self):
        (self.tmp / "plugins/theme/dot-theme").unlink()
        self.assert_refused("theme: entry plugins/theme/dot-theme is missing or not executable")

    def test_hook_script_must_exist(self):
        (self.tmp / "plugins/ai/libexec/hooks/on-apply.sh").unlink()
        self.assert_refused("ai: on-apply hook plugins/ai/libexec/hooks/on-apply.sh is missing")

    @needs_jsonschema
    def test_hook_event_must_be_known(self):
        self.edit("ai", 'event = "on-apply"', 'event = "on-boot"')
        self.assert_refused("ai: schema: hooks")

    @needs_jsonschema
    def test_hook_script_must_stay_in_libexec(self):
        self.edit("ai", 'run = "libexec/hooks/on-apply.sh"', 'run = "../../evil.sh"')
        self.assert_refused("ai: schema: hooks")

    def test_entry_plugin_names_no_legacy_route(self):
        self.edit("theme", 'verb = "list"\n', 'verb = "list"\nlegacy = "theme list"\n')
        self.assert_refused("theme: a plugin with an entry runs its own commands; drop 'legacy'")

    def test_object_fallback_needs_entry_fallback(self):
        self.edit("security", 'name = "disk"\nsummary = "disk encryption"\ndefault = "show"\n',
                  'name = "disk"\nsummary = "disk encryption"\ndefault = "show"\nfallback = true\n')
        self.assert_refused("security: object 'disk' has fallback, which needs [entry] fallback = true")

    def test_planned_needs_an_entry(self):
        self.edit("ui", '[entry]\ncommand = "dot-ui"\n', "")
        self.edit("ui", 'summary = "The primitives on offer"\n',
                  'summary = "The primitives on offer"\nplanned = true\n')
        self.assert_refused("ui: 'planned' needs an [entry]")

    @needs_jsonschema
    def test_only_a_fallback_entry_may_declare_no_command(self):
        path = self.manifest("top")
        text = path.read_text()
        rest = text[text.index("[[aliases]]"):]
        head = text[:text.index("[[objects]]")].replace("[entry]", "commands = []\n\n[entry]")
        path.write_text(head + rest)
        self.edit("top", "fallback = true\n", "")
        self.assert_refused("top: schema: commands")


class Schema(Fixture):
    def test_a_manifest_that_breaks_its_schema_is_told_only_that(self):
        """With a stand-in for the package, which only knows one fault."""
        broken = mock.Mock(path=["command", 0], message="is not valid")
        at_top = mock.Mock(path=[], message="has no name")
        validator = mock.Mock(iter_errors=lambda manifest: [broken, at_top] if manifest["domain"] == "mcp" else [])
        package = mock.Mock(Draft202012Validator=lambda schema: validator)
        self.edit("mcp", 'verb = "check"', 'verb = "doctor"')
        with mock.patch.dict(sys.modules, jsonschema=package), mock.patch.object(lint_mod, "check_schema", CHECK_SCHEMA):
            errors = [e for e in self.errors() if e.startswith("mcp")]
        self.assertEqual(errors, ["mcp: schema: command/0: is not valid", "mcp: schema: (root): has no name"])


    def test_the_program_says_that_all_is_well(self):
        package = self.tmp / "packages"
        package.mkdir()
        (package / "jsonschema.py").write_text(
            "class Draft202012Validator:\n    def __init__(self, schema): pass\n    def iter_errors(self, manifest): return []\n")
        program = [sys.executable, str(ROOT / "tools/ci/check-cli-contract.py"), "--root", str(self.tmp), "--dot", str(self.dot)]
        ran = subprocess.run(program, check=False, capture_output=True, text=True, env={**os.environ, "PYTHONPATH": str(package)})
        self.assertEqual((ran.returncode, ran.stdout, ran.stderr), (0, "CLI contract: pass\n", ""))
        self.dot.write_text(OLD_DOT)
        ran = subprocess.run(program, check=False, capture_output=True, text=True, env={**os.environ, "PYTHONPATH": str(package)})
        self.assertEqual((ran.returncode, ran.stdout), (1, ""))


class TableRoutes(Fixture):
    """Every route the command table names is one bin/dot can run."""

    def test_a_record_naming_a_missing_plugin_fails(self):
        table = {lint_mod.cli_command_table.TABLE: "dom|wash|x|@wash\ndom|top|x|@top\ncmd|soon|\n"}
        with mock.patch.object(lint_mod.cli_command_table, "expected", return_value=table):
            errors = lint_mod.check_table_routes(self.tmp)
        self.assertEqual(errors, ["'wash' runs @wash, which has no plugins/wash/dot-wash"])

    def test_a_record_naming_a_missing_route_fails(self):
        routes = self.tmp / "lib/dot/data/routes.txt"
        routes.write_text("".join(ln for ln in routes.read_text().splitlines(True) if not ln.startswith("manual|")))
        self.assert_refused("'help --manual' runs route 'manual', which lib/dot/data/routes.txt does not have")


class Table(Fixture):
    def test_stale_table_fails(self):
        self.edit("system", 'summary = "Update everything, asking first"', 'summary = "Update all"')
        self.assert_refused("lib/dot/data/commands.txt is stale")

    def test_stale_route_fragment_fails(self):
        # The manifest moves on; the plugin's fragment (P2.1) must follow it.
        self.edit("system", 'summary = "Update everything, asking first"', 'summary = "Update all"')
        self.assert_refused("plugins/system/commands.txt is stale")

    def test_edited_route_fragment_fails(self):
        fragment = self.tmp / "plugins/theme/commands.txt"
        fragment.write_text(fragment.read_text().replace("|read|", "|write|", 1))
        self.assert_refused("plugins/theme/commands.txt is stale")


class JsonCoverage(Fixture):
    """Every read command offers --json with a versioned schema (N14)."""

    def test_a_new_read_command_without_json_fails(self):
        self.append("tool", """
            [[commands]]
            verb = "check"
            effect = "read"
            summary = "A new read command"
        """)
        self.assert_refused("tool check: a read command needs --json and an output schema (N14)")

    def test_json_without_an_output_id_is_not_enough(self):
        self.edit("tool", 'output = "tool/list.v1"\n', "")
        self.assert_refused("tool list: a read command needs --json")

    def test_an_output_id_needs_its_schema_file(self):
        self.edit("tool", 'output = "tool/list.v1"', 'output = "tool/nolist.v1"')
        self.assert_refused("tool list: output 'tool/nolist.v1' has no schema schemas/cli/tool-nolist.v1.schema.json")

    def test_the_schema_file_declares_the_id(self):
        schema = self.tmp / "schemas/cli/tool-list.v1.schema.json"
        schema.write_text(schema.read_text().replace('"const": "tool/list.v1"', '"const": "tool/other.v1"'))
        self.assert_refused("does not declare schema 'tool/list.v1'")

    def test_a_command_that_has_json_must_leave_the_baseline(self):
        baseline = self.tmp / "tools/ci/cli-json-baseline.txt"
        baseline.write_text(baseline.read_text() + "tool list\n")
        self.assert_refused("tool list: has --json and a schema now; remove it")


class Command(Fixture):
    """What a person sees, and the status CI goes by."""

    def told(self):
        said = io.StringIO()
        with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
            status = lint_mod.main(["--root", str(self.tmp), "--dot", str(self.dot)])
        return status, said.getvalue()

    def test_a_clean_tree_is_status_zero(self):
        self.assertEqual(self.told(), (0, "CLI contract: pass\n"))

    def test_a_violation_is_named_and_status_one(self):
        self.edit("mcp", 'verb = "check"', 'verb = "doctor"')
        status, said = self.told()
        self.assertEqual(status, 1)
        self.assertIn("FAIL: mcp doctor: 'doctor' is not an approved verb", said)
        self.assertRegex(said, r"CLI contract: \d+ violation\(s\)\n$")

    def test_a_manifest_that_is_no_toml_is_named(self):
        self.manifest("mcp").write_text("name = ")
        self.assertIn("mcp: invalid TOML", self.told()[1])


class Runtime(Fixture):
    def test_each_old_behaviour_fails(self):
        self.dot = self.fake_dot(OLD_DOT)
        for fragment in ("runtime N10-unknown-127: an unknown command exits 1",
                         "runtime N9-short-version: 'dot -V' exits",
                         "runtime N9-v-is-verbose"):
            self.assert_refused(fragment)

    def test_version_flag_prints_one_line(self):
        self.dot = self.fake_dot(GOOD_DOT.replace('-V|--version) echo "dot 0.2.537" ;;', '-V|--version) printf "\\n DOTFILES\\nVersion 0.2.537\\n" ;;'))
        self.assert_refused("runtime N9-version-one-line")

    def test_bare_v_must_warn(self):
        self.dot = self.fake_dot(GOOD_DOT.replace('echo "use -V" >&2; ', ""))
        self.assert_refused("'dot -v' prints the version without the -V warning")

    def test_v_must_pass_on_to_the_command(self):
        self.dot = self.fake_dot(GOOD_DOT.replace('[ -n "$2" ] && shift && exec "$0" "$@"; ', ""))
        self.assert_refused("-v must pass on to the command")

    def test_without_a_baseline_every_violation_counts(self):
        (self.tmp / "tools/ci/cli-contract-baseline.txt").unlink()
        self.assertEqual(lint_mod.read_baseline(self.tmp / "tools/ci/cli-contract-baseline.txt"), set())

    def test_fixed_violation_must_leave_the_baseline(self):
        baseline = self.tmp / "tools/ci/cli-contract-baseline.txt"
        baseline.write_text(baseline.read_text() + "N9-short-version\n")
        self.assert_refused("runtime N9-short-version: fixed; remove it")


if __name__ == "__main__":
    unittest.main()
