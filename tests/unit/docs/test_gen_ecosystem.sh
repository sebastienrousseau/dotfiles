#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# tools/docs/gen_ecosystem.py renders docs/ecosystem.toml into the marked
# table of docs/ECOSYSTEM.md; --check fails when that table was edited by
# hand, when the TOML changed without it, or when a home path is gone.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_ecosystem.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gen-ecosystem-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# A copy of the files the generator reads, so the test never edits the repo.
mkdir -p "$WORK/docs" "$WORK/plugins/fleet" "$WORK/bin"
cat >"$WORK/docs/ecosystem.toml" <<'EOF'
[[component]]
repo = "dot-fleet"
own = true
command = "dot fleet"
kind = "part"
home = ["plugins/fleet"]
purpose = "Many computers"
use = "Manage them from one"

[[component]]
repo = "dot"
own = false
command = "dot"
kind = "cli"
home = ["bin"]
purpose = "The command"
use = "One name for all"
EOF
printf '# Own\n\n<!-- BEGIN GENERATED: docs/ecosystem.toml -->\n<!-- END GENERATED -->\n\nAfter it.\n' >"$WORK/README.md"
printf '# Ecosystem\n\nProse stays.\n\n<!-- BEGIN GENERATED: docs/ecosystem.toml -->\nold\n<!-- END GENERATED -->\n\nMore prose.\n' \
  >"$WORK/docs/ECOSYSTEM.md"

# gen ARGS...: run the generator against the copy; sets rc and out.
gen() {
  rc=0
  out="$(python3 "$GEN" --root "$WORK" "$@" 2>&1)" || rc=$?
}

test_start "stale_table_fails_check"
gen --check
assert_equals "1" "$rc" "the placeholder table is stale"
assert_contains "docs/ECOSYSTEM.md" "$out" "the stale file is named"

test_start "generate_writes_the_table"
gen
assert_equals "0" "$rc" "generation succeeds"
doc="$(cat "$WORK/docs/ECOSYSTEM.md")"
assert_contains "| [\`dot-fleet\`](https://github.com/sebastienrousseau/dot-fleet) | \`dot fleet\` | part | Many computers | \`plugins/fleet\` | its own |" "$doc" "a row per component"
assert_contains "| \`dot\` | \`dot\` | cli | The command | \`bin\` | this one |" "$doc" "no link where no repository is"
assert_contains "Prose stays." "$doc" "text outside the markers is kept"
assert_contains "More prose." "$doc" "on both sides"
readme="$(cat "$WORK/README.md")"
assert_contains "| [\`dot-fleet\`](https://github.com/sebastienrousseau/dot-fleet) (\`dot fleet\`) | Many computers | Manage them from one |" "$readme" "the README has the same component"
assert_contains "| \`dot\` | The command | One name for all |" "$readme" "a command that is the name is not said twice"

test_start "the_readme_of_another_repository"
printf 'Ours.\n<!-- BEGIN GENERATED: docs/ecosystem.toml -->\n<!-- END GENERATED -->\n' >"$WORK/other.md"
gen --readme "$WORK/other.md" --check
assert_equals "1" "$rc" "an empty table is stale"
gen --readme "$WORK/other.md"
assert_contains "One name for all" "$(cat "$WORK/other.md")" "the list is written"
gen --readme "$WORK/other.md" --check
assert_equals "0" "$rc" "and is current then"
printf 'No marks.\n' >"$WORK/none.md"
gen --readme "$WORK/none.md"
assert_equals "1:No marks." "$rc:$(cat "$WORK/none.md")" "a README without the marks is refused, and left alone"

test_start "fresh_table_passes_check"
gen --check
assert_equals "0" "$rc" "a regenerated table is current"

test_start "hand_edit_fails_check"
sed -i.bak 's/| its own |/| elsewhere |/' "$WORK/docs/ECOSYSTEM.md"
gen --check
assert_equals "1" "$rc" "a hand edit to the table fails"

test_start "toml_change_without_regeneration_fails_check"
gen
sed -i.bak 's/Many computers/One computer/' "$WORK/docs/ecosystem.toml"
gen --check
assert_equals "1" "$rc" "a TOML change the table does not show fails"

test_start "missing_home_fails"
sed -i.bak 's|plugins/fleet|plugins/gone|' "$WORK/docs/ecosystem.toml"
gen --check
assert_equals "1" "$rc" "a home path that does not exist fails"
assert_contains "plugins/gone" "$out" "and is named"

test_start "repository_table_is_current"
rc=0
out="$(python3 "$GEN" --check 2>&1)" || rc=$?
assert_equals "0" "$rc" "docs/ECOSYSTEM.md matches docs/ecosystem.toml"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
