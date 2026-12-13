#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Contract tests for schemas/cli/doctor.v1.schema.json and _doctor_path_shadow (P2.7).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCHEMA="$REPO_ROOT/schemas/cli/doctor.v1.schema.json"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/doctor-schema.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

test_start "doctor_schema_is_valid_json_schema"
assert_file_exists "$SCHEMA" "schemas/cli/doctor.v1.schema.json exists"
python3 -c 'import json, sys; d=json.load(open(sys.argv[1])); assert set(["status","verdict","total","passed","warnings","failures","results"]).issubset(d["required"])' "$SCHEMA"
assert_equals 0 $? "doctor schema declares all required fields"

test_start "doctor_json_matches_schema_and_detects_dot_path_shadow"
mkdir -p "$WORK/shadow" "$WORK/home/.config" "$WORK/home/.local/share" "$WORK/home/.local/state"
cat >"$WORK/shadow/dot" <<'SH'
#!/usr/bin/env bash
echo "dot - graphviz version 12.0.0"
SH
chmod +x "$WORK/shadow/dot"
out="$(HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" XDG_DATA_HOME="$WORK/home/.local/share" \
  XDG_STATE_HOME="$WORK/home/.local/state" PATH="$WORK/shadow:$PATH" NO_COLOR=1 \
  bash "$REPO_ROOT/scripts/diagnostics/doctor.sh" --json 2>/dev/null || true)"
python3 - "$SCHEMA" "$out" <<'PY'
import json, sys
schema = json.load(open(sys.argv[1]))
doc = json.loads(sys.argv[2])
for key in schema["required"]:
    assert key in doc, f"missing key {key}"
assert doc["status"] in ("healthy", "unhealthy")
assert isinstance(doc["results"], list)
shadows = [r for r in doc["results"] if r["check"] == "dot PATH shadow" and r["status"] == "warn"]
assert shadows, "expected dot PATH shadow warning"
PY
assert_equals 0 $? "dot doctor --json conforms to doctor.v1 schema and warns on Graphviz dot shadow"

test_summary
