#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-breakage.py (P1.33 / F5): each kind of break
# is made in a small repository, and must be named.
# test-needs: go
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-breakage.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/breakage.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FIXTURE="$WORK/repo"
mkdir -p "$FIXTURE/plugins/demo" "$FIXTURE/schemas/cli" "$FIXTURE/core"
git -C "$FIXTURE" init -q
git -C "$FIXTURE" config user.email "test@example.com"
git -C "$FIXTURE" config user.name "Test"
git -C "$FIXTURE" config commit.gpgsign false
git -C "$FIXTURE" config tag.gpgsign false

cat >"$FIXTURE/plugins/demo/dot-plugin.toml" <<'TOML'
domain = "demo"

[[commands]]
verb = "show"

[[commands]]
object = "score"
verb = "show"
output = "demo/score.v1"

[[commands.flags]]
long = "json"
short = "j"

[[commands.flags]]
long = "since"
value = "date"

[[commands]]
verb = "future"
planned = true

[[aliases]]
name = "sc"
target = "demo score"
kind = "shortcut"

[[aliases]]
name = "old"
target = "demo show"
kind = "deprecated"
until = "0.2.0"
TOML

cat >"$FIXTURE/schemas/cli/flags.json" <<'JSON'
{
  "flags": [{ "long": "quiet", "short": "q" }],
  "exit_codes": [{ "code": 0 }, { "code": 64 }]
}
JSON

cat >"$FIXTURE/schemas/cli/errors.json" <<'JSON'
{ "errors": [
  { "id": "dot.cli.E0001", "name": "unknown", "exit": 127 },
  { "id": "dot.cli.E0002", "name": "old", "retired": "0.0.9" }
] }
JSON

cat >"$FIXTURE/schemas/cli/demo.v1.schema.json" <<'JSON'
{
  "type": "object",
  "required": ["status"],
  "$defs": {
    "check": {
      "type": "object",
      "required": ["name"],
      "properties": { "name": { "type": "string" }, "took": { "type": "integer" } }
    }
  },
  "properties": {
    "schema": { "const": "demo/score.v1" },
    "status": { "type": "string", "enum": ["ok", "fail"] },
    "version": { "type": "string", "description": "Before" },
    "checks": { "type": "array", "items": { "$ref": "#/$defs/check" } },
    "by_name": { "type": "object", "additionalProperties": { "$ref": "#/$defs/check" } }
  }
}
JSON

cat >"$FIXTURE/schemas/cli/manifest.v1.schema.json" <<'JSON'
{ "type": "object", "required": ["name"], "properties": { "name": { "type": "string" }, "note": { "type": "string" } } }
JSON

API="$FIXTURE/core/api.go"
cat >"$API" <<'GO'
package core

import "io"

const (
	Low = iota
	High
)

const Limit = 10

var Default Engine

type Engine struct {
	Name string
	size int
}

type Runner interface {
	Run(name string) error
}

func (e *Engine) Start(w io.Writer) error { return nil }

func Run(name string, count int) error { return nil }
GO
mkdir -p "$FIXTURE/core/internal/x" "$FIXTURE/core/cmd/tool"
printf 'package x\n\nfunc Inner() {}\n' >"$FIXTURE/core/internal/x/x.go"
printf 'package main\n\nfunc Tool() {}\n\nfunc main() {}\n' >"$FIXTURE/core/cmd/tool/main.go"
printf 'package core\n\nfunc OnlyWindows() {}\n' >"$FIXTURE/core/sys_windows.go"

git -C "$FIXTURE" add -A
git -C "$FIXTURE" commit -qm "v1"
git -C "$FIXTURE" tag v0.1.0

MANIFEST="$FIXTURE/plugins/demo/dot-plugin.toml"
SCHEMA="$FIXTURE/schemas/cli/demo.v1.schema.json"
INPUT="$FIXTURE/schemas/cli/manifest.v1.schema.json"
FLAGS="$FIXTURE/schemas/cli/flags.json"
ERRORS="$FIXTURE/schemas/cli/errors.json"
ALLOWED="$FIXTURE/tools/ci/breakage-allowed.toml"

check() { python3 "$CHECK" --repo "$FIXTURE" --base "${1:-v0.1.0}" 2>&1; }

# edit <file> <python expression on the text s>
edit() {
  python3 -c '
import sys
s = open(sys.argv[1]).read()
new = eval(sys.argv[2])
assert new != s, "the edit changed nothing"
open(sys.argv[1], "w").write(new)' "$1" "$2"
}

# breaks <file> <edit> <message>: the edit fails the check, which names it.
breaks() {
  local out rc
  edit "$1" "$2" || return
  out="$(check)" && rc=0 || rc=$?
  assert_equals 1 "$rc" "it fails"
  assert_contains "$3" "$out" "and says: $3"
  git -C "$FIXTURE" checkout -q -- .
}

# keeps <file> <edit> <what>: the edit breaks nobody.
keeps() {
  local out rc
  edit "$1" "$2" || return
  out="$(check)" && rc=0 || rc=$?
  assert_equals 0 "$rc" "$3 passes ($out)"
  git -C "$FIXTURE" checkout -q -- .
}

test_start "an_unchanged_tree_passes"
out="$(check)"
assert_equals 0 $? "nothing to report ($out)"

test_start "an_error_id_is_kept"
breaks "$ERRORS" 's.replace("E0001", "E0003")' "error id dot.cli.E0001 removed, not retired"
breaks "$ERRORS" 's.replace("unknown", "usage")' "error id dot.cli.E0001 means usage, not unknown"
breaks "$ERRORS" 's.replace("127", "64")' "error id dot.cli.E0001 exits 64, not 127"
breaks "$ERRORS" 's.replace(", \"retired\": \"0.0.9\"", "")' "error id dot.cli.E0002 was retired and is used again"
keeps "$ERRORS" 's.replace("127 }", "127, \"retired\": \"0.1.1\" }")' "retiring an id"

test_start "a_removed_command"
breaks "$MANIFEST" 's.replace("verb = \"show\"\n\n[[commands]]\nobject", "verb = \"list\"\n\n[[commands]]\nobject")' \
  "command 'demo show' removed"
# Another command still has the verb "show".
breaks "$MANIFEST" 's.replace("object = \"score\"", "object = \"mark\"")' "command 'demo score show' removed"
breaks "$MANIFEST" 's.replace("output =", "planned = true\noutput =")' "command 'demo score show' removed"
keeps "$MANIFEST" 's.replace("verb = \"future\"\nplanned = true", "verb = \"other\"\nplanned = true")' "a command never built"

test_start "a_removed_or_changed_flag"
breaks "$MANIFEST" 's.replace("long = \"since\"", "long = \"after\"")' "'demo score show' lost its flag --since"
breaks "$MANIFEST" 's.replace("short = \"j\"\n", "")' "'demo score show' lost its flag -j"
breaks "$MANIFEST" 's.replace("value = \"date\"\n", "")' "'demo score show' --since no longer takes a value"
breaks "$MANIFEST" 's.replace("short = \"j\"\n", "value = \"file\"\nshort = \"j\"\n")' "'demo score show' --json now needs a value"
breaks "$FLAGS" 's.replace("\"long\": \"quiet\", \"short\": \"q\"", "\"long\": \"quiet\"")' "family flag -q removed"
breaks "$FLAGS" 's.replace("{ \"long\": \"quiet\", \"short\": \"q\" }", "")' "family flag --quiet removed"
breaks "$FLAGS" 's.replace(", { \"code\": 64 }", "")' "exit code 64 removed"

test_start "a_changed_json_output_id"
breaks "$MANIFEST" 's.replace("demo/score.v1", "demo/score.v2")' "'demo score show' no longer prints demo/score.v1"

test_start "aliases"
breaks "$MANIFEST" 's.replace("kind = \"shortcut\"", "kind = \"removed\"")' "shortcut 'sc' removed"
keeps "$MANIFEST" 's.replace("kind = \"shortcut\"", "kind = \"deprecated\"")' "deprecating a shortcut"
keeps "$MANIFEST" 's.replace("kind = \"deprecated\"", "kind = \"removed\"")' "removing a deprecated name"

test_start "a_json_field_removed_at_any_depth"
breaks "$SCHEMA" 's.replace("\"version\": { \"type\": \"string\", \"description\": \"Before\" },", "")' "version: removed"
breaks "$SCHEMA" 's.replace(", \"took\": { \"type\": \"integer\" }", "")' "checks[].took: removed"
breaks "$SCHEMA" 's.replace(", \"took\": { \"type\": \"integer\" }", "")' "by_name.*.took: removed"

test_start "a_json_type_changed"
breaks "$SCHEMA" 's.replace("\"type\": \"object\",\n  \"required\": [\"status\"]", "\"type\": \"array\",\n  \"required\": [\"status\"]")' \
  "(top level): type changed from object to array"
breaks "$SCHEMA" 's.replace("\"took\": { \"type\": \"integer\" }", "\"took\": { \"type\": [\"integer\", \"null\"] }")' \
  "checks[].took: type changed from integer to integer|null"
breaks "$SCHEMA" 's.replace("{ \"type\": \"string\", \"description\": \"Before\" }", "{}")' "version: type changed from string to any"

test_start "a_json_value_or_promise_dropped"
breaks "$SCHEMA" 's.replace("\"ok\", \"fail\"", "\"ok\"")' "status: value \"fail\" dropped"
breaks "$SCHEMA" 's.replace("score.v1", "score.v9")' "schema: value \"demo/score.v1\" dropped"
breaks "$SCHEMA" 's.replace("\"required\": [\"name\"],", "")' "checks[].name: no longer always present"

test_start "a_schema_may_grow"
keeps "$SCHEMA" 's.replace("\"ok\", \"fail\"", "\"ok\", \"fail\", \"warn\"")' "a new value"
keeps "$SCHEMA" 's.replace("\"version\": {", "\"extra\": { \"type\": \"string\" }, \"version\": {")' "a new field"
keeps "$SCHEMA" 's.replace("Before", "After")' "another description"
keeps "$SCHEMA" 's.replace("\"items\": { \"$ref\": \"#/$defs/check\" }", "\"items\": { \"type\": \"object\", \"required\": [\"name\"], \"properties\": { \"name\": { \"type\": \"string\" }, \"took\": { \"type\": \"integer\" } } }")' \
  "the same shape written without a reference"

test_start "the_plugin_manifest_is_read_not_printed"
breaks "$INPUT" 's.replace("[\"name\"]", "[\"name\", \"note\"]")' "note: now required"
keeps "$INPUT" 's.replace("[\"name\"]", "[]")' "asking for less"

test_start "a_schema_file_removed"
rm "$SCHEMA"
out="$(check)"
assert_equals 1 $? "it fails"
assert_contains "schema removed: schemas/cli/demo.v1.schema.json" "$out" "and names the file"
git -C "$FIXTURE" checkout -q -- .

test_start "go_functions_and_methods"
breaks "$API" 's.replace("func Run(", "func run(")' "core: Run removed"
breaks "$API" 's.replace("count int", "count int64")' "core: Run changed from func(string, int) error to func(string, int64) error"
breaks "$API" 's.replace("(w io.Writer)", "()")' "core: Engine.Start changed from (*Engine) func(io.Writer) error to (*Engine) func() error"
keeps "$API" 's.replace("name string, count int", "label string, n int")' "other parameter names"
keeps "$API" 's.replace("import \"io\"", "import stdio \"io\"").replace("io.Writer", "stdio.Writer")' "an import under another name"

test_start "go_constants_and_variables"
breaks "$API" 's.replace("const Limit = 10\n", "")' "core: Limit removed"
breaks "$API" 's.replace("Limit = 10", "Limit = 11")' "core: Limit changed from const 10 to const 11"
breaks "$API" 's.replace("\tHigh\n", "\tMid\n\tHigh\n")' "core: High changed"
breaks "$API" 's.replace("var Default Engine", "var Default *Engine")' "core: Default changed from var Engine to var *Engine"

test_start "go_types"
breaks "$API" 's.replace("Name string", "Name []byte")' "core: Engine.Name changed from field string to field []byte"
breaks "$API" 's.replace("\tRun(name string) error\n", "\tRun(name string) error\n\tStop()\n")' "core: Runner changed"
keeps "$API" 's.replace("size int", "size int64\n\tLabel string")' "a private field, or a new one"

test_start "go_code_for_one_system"
rm "$FIXTURE/core/sys_windows.go"
out="$(check)"
assert_equals 1 $? "a symbol only Windows has is missed too"
assert_contains "core: OnlyWindows removed (windows)" "$out" "and the system named"
git -C "$FIXTURE" checkout -q -- .

test_start "go_code_nobody_can_import"
rm -r "$FIXTURE/core/internal" "$FIXTURE/core/cmd"
out="$(check)"
assert_equals 0 $? "main and internal packages are no API ($out)"
git -C "$FIXTURE" checkout -q -- .

test_start "a_deliberate_break_is_written_down"
mkdir -p "$FIXTURE/tools/ci"
edit "$API" 's.replace("const Limit = 10\n", "")'
allow() { printf '[[break]]\nbase = "%s"\nwhat = "%s"\nreason = "%s"\n' "$@" >"$ALLOWED"; }
allow v0.1.0 "core: Limit removed" "nobody used it"
out="$(check)"
assert_equals 0 $? "an entry for this release and this break lets it pass"
assert_contains "allowed: core: Limit removed (nobody used it)" "$out" "and is printed"
allow v0.0.9 "core: Limit removed" "nobody used it"
check >/dev/null
assert_equals 1 $? "an entry for another release does not"
allow v0.1.0 "core: Limit removed" ""
out="$(check)"
assert_equals 1 $? "nor one without a reason"
assert_contains "needs a reason" "$out" "which it asks for"
git -C "$FIXTURE" checkout -q -- .
out="$(check)"
assert_equals 1 $? "an entry that matches nothing fails"
allow v0.1.0 "core: Nothing removed" "a slip of the pen"
assert_contains "matches no break: core: Nothing removed" "$(check)" "and is named"
rm -r "$FIXTURE/tools"

test_start "no_go_no_pass"
mkdir -p "$WORK/nogo"
for tool in git python3; do ln -s "$(command -v "$tool")" "$WORK/nogo/$tool"; done
out="$(PATH="$WORK/nogo" python3 "$CHECK" --repo "$FIXTURE" --base v0.1.0 2>&1)"
assert_equals 2 $? "without go the check cannot run, and says so"
assert_contains "needs go" "$out" "with the reason"

test_start "a_go_symbol_moved_within_its_package_passes"
cp "$API" "$FIXTURE/core/kept.go"
edit "$FIXTURE/core/kept.go" 's.replace("func Run(name string, count int) error { return nil }", "")'
printf 'package core\n\nfunc Run(a string, b int) error { return nil }\n' >"$FIXTURE/core/moved.go"
rm "$FIXTURE/core/api.go"
out="$(python3 "$CHECK" --repo "$FIXTURE" --base v0.1.0 2>&1)"
assert_equals 0 $? "the same names in other files of the package are no change ($out)"
mkdir -p "$FIXTURE/core/other"
mv "$FIXTURE/core/moved.go" "$FIXTURE/core/other/moved.go"
err="$(python3 "$CHECK" --repo "$FIXTURE" --base v0.1.0 2>&1)"
assert_equals 1 $? "but another package is"
assert_contains "core: Run removed" "$err" "which names the package it left"
rm -r "$FIXTURE/core/other" "$FIXTURE/core/kept.go"
git -C "$FIXTURE" checkout -- core/api.go

test_start "real_repo_passes_against_latest_tag"
if git -C "$REPO_ROOT" tag --list 'v*' | grep -q .; then
  out="$(python3 "$CHECK" --repo "$REPO_ROOT" 2>&1)"
  assert_equals 0 $? "this repository breaks nothing the last release had ($out)"
else
  assert_equals 0 0 "shallow clone has no v* tags (checked in core-contracts.yml with fetch-depth: 0)"
fi

test_summary
