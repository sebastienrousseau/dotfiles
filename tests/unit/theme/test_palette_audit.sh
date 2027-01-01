#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Contract tests for the deterministic terminal palette quality audit.
# shellcheck disable=SC1090,SC1091,SC2034

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

AUDIT="$REPO_ROOT/plugins/theme/libexec/audit-palettes.py"
CATALOG="$REPO_ROOT/defaults/.theme-manifest/themes.toml"
WORK="$(mktemp -d -t dot-palette-audit.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

test_start "palette_audit_exists"
assert_file_exists "$AUDIT"

test_start "palette_audit_is_executable"
assert_exit_code 0 "test -x '$AUDIT'"

human="$WORK/audit.txt"
catalog_rc=0
python3 "$AUDIT" "$CATALOG" >"$human" || catalog_rc=$?

test_start "palette_catalog_satisfies_quality_contract"
assert_equals "0" "$catalog_rc"

test_start "palette_catalog_reports_all_themes"
assert_file_contains "$human" "296/296 themes passed"

first="$WORK/first.json"
second="$WORK/second.json"
python3 "$AUDIT" "$CATALOG" --json >"$first"
python3 "$AUDIT" "$CATALOG" --json >"$second"

test_start "palette_audit_json_is_deterministic"
assert_exit_code 0 "cmp -s '$first' '$second'"

test_start "palette_audit_json_contract_is_versioned"
assert_output_contains '1.0|296|296|0|0' \
  "python3 -c 'import json; d=json.load(open(\"$first\")); s=d[\"summary\"]; print(d[\"schema_version\"], s[\"themes\"], s[\"passed\"], s[\"failed\"], s[\"failures\"], sep=\"|\")'"

test_start "palette_audit_enforces_contract_minima"
assert_exit_code 0 "python3 -c '
import json
d=json.load(open(\"$first\"))
m=[r[\"metrics\"] for r in d[\"results\"]]
assert min(x[\"text_contrast\"] for x in m) >= 7
assert min(x[\"status_text_contrast\"] for x in m) >= 7
assert min(x[\"focus_contrast\"] for x in m) >= 3
for k in (\"selection_contrast\", \"block_text_contrast\", \"container_text_contrast\", \"grey_text_contrast\", \"structural_text_contrast\", \"cursor_text_contrast\",
          \"surface_text_contrast\", \"muted_text_contrast\", \"ansi_truecolor_contrast\"):
    assert min(x[k] for x in m) >= 7, k
assert min(x[\"ansi_256_contrast\"] for x in m) >= 4.5
assert min(x[\"support_delta_e\"] for x in m) >= 18
assert min(x[\"semantic_cvd_delta_e\"] for x in m) >= 8
'"

broken="$WORK/broken.toml"
cat >"$broken" <<'TOML'
[themes.broken-dark]
mode = "dark"

[themes.broken-dark.term]
bg = "#101010"
fg = "#111111"
cursor = "#101010"
cursor_text = "#111111"
sel_bg = "#101010"
sel_fg = "#111111"
c1 = "#111111"
c2 = "#111111"
c3 = "#111111"
c4 = "#111111"
c5 = "#111111"
c6 = "#111111"
c7 = "#111111"
c8 = "#111111"
c9 = "#111111"
c10 = "#111111"
c11 = "#111111"
c12 = "#111111"
c13 = "#111111"
c14 = "#111111"
c15 = "#111111"
grey0 = "#111111"
grey1 = "#111111"
grey2 = "#111111"
grey3 = "#111111"
grey4 = "#111111"
grey5 = "#111111"
grey6 = "#111111"
grey7 = "#111111"
grey8 = "#111111"
grey9 = "#111111"
grey10 = "#111111"
grey11 = "#111111"

[themes.broken-dark.ui]
accent = "#101010"
accent_text = "#111111"
secondary = "#101010"
tertiary = "#101010"
text_muted = "#111111"
accent_on_surface = "#111111"
secondary_on_surface = "#111111"
tertiary_on_surface = "#111111"
secondary_container = "#101010"
on_secondary_container = "#111111"
error = "#101010"
warning = "#101010"
success = "#101010"
info = "#101010"
panel = "#101010"
border = "#101010"
TOML

broken_output="$WORK/broken.txt"
broken_rc=0
python3 "$AUDIT" "$broken" >"$broken_output" || broken_rc=$?

test_start "palette_audit_rejects_broken_palette"
assert_equals "1" "$broken_rc"

test_start "palette_audit_names_actionable_failures"
assert_file_contains "$broken_output" "text_contrast"
assert_file_contains "$broken_output" "semantic_cvd_delta_e"
assert_file_contains "$broken_output" "structural_text_contrast"
assert_file_contains "$broken_output" "cursor_text_contrast"
assert_file_contains "$broken_output" "block_text_contrast"
assert_file_contains "$broken_output" "container_text_contrast"
assert_file_contains "$broken_output" "grey_text_contrast"

test_start "palette_audit_lists_failures_in_contract_order"
assert_equals "text_contrast 1.008 7.0
status_text_contrast 1.008 7.0
block_text_contrast 1.008 7.0
container_text_contrast 1.008 7.0
grey_text_contrast 1.008 7.0
focus_contrast 1.0 3.0
selection_contrast 1.008 7.0
structural_text_contrast 1.008 7.0
cursor_text_contrast 1.008 7.0
surface_text_contrast 1.008 7.0
muted_text_contrast 1.008 7.0
ansi_truecolor_contrast 1.008 7.0
ansi_256_contrast 1.0 4.5
support_delta_e 0.0 18.0
semantic_cvd_delta_e 0.0 8.0" "$(python3 "$AUDIT" "$broken" --json | python3 -c 'import json,sys
for f in json.load(sys.stdin)["results"][0]["failures"]: print(f["check"], f["actual"], f["minimum"])')" \
  "every check, with its measure and its minimum"

# An incomplete palette names the first thing it lacks, and has no metrics.
incomplete() { # incomplete <sed expression>: "<mode> <failure> <metrics>"
  sed "$1" "$broken" >"$WORK/incomplete.toml"
  python3 "$AUDIT" "$WORK/incomplete.toml" --json | python3 -c 'import json,sys
r = json.load(sys.stdin)["results"][0]
print(r["mode"], *[(f["check"], f["actual"], f["minimum"]) for f in r["failures"]], r["metrics"])'
}
test_start "palette_audit_reports_an_incomplete_palette"
assert_equals "sepia ('schema', \"invalid mode: 'sepia'\", 'complete valid palette') {}" "$(incomplete 's/^mode = .*/mode = "sepia"/')" "an unknown mode"
assert_equals "unknown ('schema', \"'mode'\", 'complete valid palette') {}" "$(incomplete '/^mode/d')" "no mode"
assert_equals "dark ('schema', \"'sel_bg'\", 'complete valid palette') {}" "$(incomplete '/^sel_bg/d; /^cursor =/d; /^c9/d')" "the first missing slot"
assert_equals "dark ('schema', \"'cursor_text'\", 'complete valid palette') {}" "$(incomplete '/^cursor/d; /^grey4/d; /^info/d')" "the cursor's text"
assert_equals "dark ('schema', \"invalid colour: '#12'\", 'complete valid palette') {}" "$(incomplete 's/^grey7 = .*/grey7 = "#12"/; /^c3/d; /^info/d')" "a bad colour"

test_start "palette_audit_measures_the_status_label"
assert_equals "5.317" "$(
  sed 's/^error = .*/error = "#808080"/; s/^warning = .*/warning = "#808080"/; s/^success = .*/success = "#808080"/; s/^info = .*/info = "#808080"/' "$broken" >"$WORK/status.toml"
  printf 'status_text = "#000000"\n' >>"$WORK/status.toml"
  python3 "$AUDIT" "$WORK/status.toml" --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["results"][0]["metrics"]["status_text_contrast"])'
)" "status_text is used when the palette has one"

test_start "palette_audit_schema_is_committed"
assert_file_exists "$REPO_ROOT/schemas/palette-audit.schema.json"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
