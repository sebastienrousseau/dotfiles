#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# tools/docs/gen_windows_parity.py renders what CI saw each command do on
# Windows into docs/reference/POWERSHELL_PARITY.md. --check fails when the
# table is stale, --transcripts when Windows answered something else, and
# windows-native-commands.ps1 when a command needs bash after all.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_windows_parity.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gen-windows-parity.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

mkdir -p "$WORK/lib/dot/data" "$WORK/docs/reference" "$WORK/tools/ci"
cat >"$WORK/lib/dot/data/commands.txt" <<'EOF'
dom|box|list||boxes
cmd|box list|@box list|read|Boxes
cmd|box show|@box show|read|One box
cmd|box check|@box check|read|Check the boxes
cmd|box set|@box set|write|Fill a box
cmd|box new||write|Not built yet
flag|box list|json|j||JSON
flag|box check|json|j||JSON
alias|boxes|shortcut|box list|
EOF
cat >"$WORK/tools/ci/windows-parity.json" <<'EOF'
{"native": [{"run": "version", "exit": 0}, {"run": "boxes", "exit": 0}, {"run": "box show", "exit": 1}],
 "no_report": {"box check": "no box"}}
EOF
PAGE="$WORK/docs/reference/POWERSHELL_PARITY.md"
printf '# Parity\n\n<!-- BEGIN GENERATED: tools/docs/gen_windows_parity.py -->\n<!-- END GENERATED -->\n\nMore prose.\n' >"$PAGE"

# gen ARGS...: run the generator against the copy; sets rc and out.
gen() {
  rc=0
  out="$(python3 "$GEN" --root "$WORK" "$@" 2>&1)" || rc=$?
}

test_start "parity_table_claims_only_what_ran"
gen --check
assert_equals "1" "$rc" "an empty table is stale"
gen
assert_equals "0" "$rc" "the table is written: $out"
assert_equals "| \`box\` | \`dot boxes\` | \`list\` | \`check\` (no box) | \`show\` | \`set\` |" \
  "$(grep '^| `box`' "$PAGE")" "each command is under what CI saw of it, and a planned one nowhere"
assert_file_contains "$PAGE" "More prose." "the prose stays"
gen --check
assert_equals "0" "$rc" "and the table is current"

test_start "parity_check_fails_on_a_new_command"
printf 'cmd|box open|@box open|write|Open a box\n' >>"$WORK/lib/dot/data/commands.txt"
gen --check
assert_equals "1" "$rc" "the manifests changed and the page did not"
assert_contains "is stale; run \`make generate\`" "$out" "the message says what to do"

test_start "parity_fact_about_no_case_fails"
sed 's/"box check"/"box gone"/' "$WORK/tools/ci/windows-parity.json" >"$WORK/facts"
cp "$WORK/tools/ci/windows-parity.json" "$WORK/facts.bak"
mv "$WORK/facts" "$WORK/tools/ci/windows-parity.json"
gen
assert_equals "1" "$rc" "a reason for a case that does not run is refused"
assert_contains "'box gone', which has no --json case" "$out" "and named"
mv "$WORK/facts.bak" "$WORK/tools/ci/windows-parity.json"

# transcript LIST CHECK: what a Windows runner answered, in $WORK/windows.json.
transcript() {
  printf '{"os": "windows", "cases": {"dot box list --json": %s, "dot box check --json": %s}}\n' \
    "$1" "$2" >"$WORK/windows.json"
}
REPORT='{"rc": 1, "json": {}}' ERROR='{"rc": 1}'

test_start "parity_table_is_held_to_what_windows_answered"
transcript "$REPORT" "$ERROR"
gen --transcripts "$WORK/windows.json"
assert_equals "0:" "$rc:$out" "a transcript that says what the table says"
transcript "$ERROR" "$ERROR"
gen --transcripts "$WORK/windows.json"
assert_equals "1" "$rc" "a report that did not come"
assert_contains "'dot box list --json' gave status 1 and no report on windows" "$out" "it is named"
transcript "$REPORT" "$REPORT"
gen --transcripts "$WORK/windows.json"
assert_equals "1" "$rc" "a report where the table says there is none"
printf '{"os": "windows", "cases": {}}\n' >"$WORK/windows.json"
gen --transcripts "$WORK/windows.json"
assert_contains "'dot box list --json' was not run on windows" "$out" "a case that did not run"

test_start "parity_page_is_current"
rc=0
out="$(python3 "$GEN" --check 2>&1)" || rc=$?
assert_equals "0:" "$rc:$out" "docs/reference/POWERSHELL_PARITY.md matches the manifests"

print_summary
