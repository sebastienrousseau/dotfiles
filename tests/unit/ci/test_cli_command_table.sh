#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/cli_command_table.py helpers.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "cli_command_table_helpers_cover_spelling_route_and_records"
python3 - "$REPO_ROOT/tools/ci/cli_command_table.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("cli_command_table", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

assert mod.spelling("theme", {"verb": "set"}) == "theme set"
assert mod.spelling("theme", {"object": "wallpaper", "verb": "set"}) == "theme wallpaper set"

manifest = {
    "default": "show",
    "summary": "Theme tools",
    "entry": {"fallback": True},
    "objects": [{"name": "wallpaper", "default": "set", "fallback": True, "summary": "Wallpapers"}],
    "commands": [
        {
            "object": "wallpaper",
            "verb": "set",
            "effect": "write",
            "summary": "Set wallpaper",
            "flags": [{"long": "--dry-run", "short": "-n", "summary": "Preview"}],
            "args": {"values": ["sync", "rotate"], "complete": "files"},
        },
        {
            "verb": "future",
            "effect": "read",
            "planned": True,
            "summary": "Planned command",
        },
    ],
    "aliases": [{"name": "th", "kind": "shortcut", "target": "theme"}],
}

assert mod.route("theme", manifest, manifest["commands"][0]) == "@theme wallpaper set"
assert mod.route("theme", manifest, manifest["commands"][1]) == ""
assert mod.route("theme", {"commands": []}, {"verb": "x", "legacy": "old"}) == "old"

dom_rows = mod.domain_records("theme", manifest)
assert dom_rows[0] == "dom|theme|show|@theme|Theme tools"
assert dom_rows[1] == "obj|theme wallpaper|set|@theme|Wallpapers"
assert dom_rows[2].startswith("cmd|theme wallpaper set|@theme wallpaper set|write|")
assert dom_rows[3].startswith("cmd|theme future||read|")

comp_rows = mod.plugin_completion_records("theme", manifest)
assert comp_rows[0] == "flag|theme wallpaper set|--dry-run|-n||Preview"
assert comp_rows[1] == "arg|theme wallpaper set|sync rotate|files|"

alias_rows = mod.alias_records(manifest)
assert alias_rows == ["alias|th|shortcut|theme|"]
PY
assert_equals 0 $? "all cli_command_table.py helper assertions pass"

test_summary
