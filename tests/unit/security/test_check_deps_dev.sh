#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# shellcheck disable=SC1090,SC1091,SC2034
# Unit tests for tools/ci/check-deps-dev.sh — the deps.dev Insights
# API supply-chain validator.
#
# The script's network calls (curl → api.deps.dev) are shimmed to
# return canned fixtures so the test is hermetic and fast.
#
# Regression for: GH-877
# Why: drift in the API-response parser would silently hide advisories
# the scan is supposed to surface — worse than no scan at all.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$REPO_ROOT/tests/framework/assertions.sh"

SCRIPT="$REPO_ROOT/tools/ci/check-deps-dev.sh"

# -----------------------------------------------------------------------------
# Structural
# -----------------------------------------------------------------------------

test_start "script_exists"
assert_file_exists "$SCRIPT" "deps.dev checker should exist"

test_start "script_uses_pipefail"
assert_file_contains "$SCRIPT" "set -uo pipefail" "checker must enforce strict mode"

test_start "script_supports_threshold"
assert_file_contains "$SCRIPT" "DEPS_DEV_SEVERITY_THRESHOLD" \
  "checker must read a configurable severity threshold"

test_start "script_supports_exceptions"
assert_file_contains "$SCRIPT" "is_excepted" \
  "checker must check the exceptions file"

test_start "script_supports_sarif_output"
# Use plain fixed-string match (assert_file_contains uses grep -F).
assert_file_contains "$SCRIPT" "SARIF_OUT" \
  "checker must accept SARIF output env var"

# -----------------------------------------------------------------------------
# Behavioural: shim the deps.dev API with canned fixtures.
# -----------------------------------------------------------------------------

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Build a fake repo with one npm dep so the scanner has something to query.
fake_repo="$tmp/fake-repo"
mkdir -p "$fake_repo/.github/workflows" "$fake_repo/docs/security"
cat >"$fake_repo/package.json" <<'JSON'
{
  "name": "fixture",
  "version": "0.0.0",
  "dependencies": {
    "examplepkg": "1.2.3"
  }
}
JSON

# Mock deps.dev server backed by a directory of fixture files.
mirror="$tmp/mirror"
mkdir -p "$mirror"

# Fixture 1: version response with one advisory key.
cat >"$mirror/version_with_advisory.json" <<'JSON'
{
  "versionKey": {"system": "NPM", "name": "examplepkg", "version": "1.2.3"},
  "advisoryKeys": [{"id": "GHSA-xxxx-yyyy-zzzz"}]
}
JSON

# Fixture 2: advisory response with severity HIGH.
cat >"$mirror/advisory_high.json" <<'JSON'
{
  "advisoryKey": {"id": "GHSA-xxxx-yyyy-zzzz"},
  "severity": [{"type": "HIGH", "score": "7.5"}]
}
JSON

# Fixture 3: version response with no advisories.
cat >"$mirror/version_clean.json" <<'JSON'
{
  "versionKey": {"system": "NPM", "name": "examplepkg", "version": "1.2.3"},
  "advisoryKeys": []
}
JSON

# curl shim — routes API paths to the right fixture based on URL shape.
curl_shim="$tmp/curl"
cat >"$curl_shim" <<EOF
#!/usr/bin/env bash
# Capture the URL (last arg by convention).
url=""
for a in "\$@"; do url="\$a"; done
case "\$url" in
  *advisories*) cat "$mirror/\${FIXTURE_ADVISORY:-advisory_high.json}" ;;
  *versions*)   cat "$mirror/\${FIXTURE_VERSION:-version_with_advisory.json}" ;;
  *)            echo "{}" ;;
esac
EOF
chmod +x "$curl_shim"

# 1. Negative test: with an advisory at HIGH severity, scanner must exit non-zero.
test_start "scanner_flags_high_advisory"
set +e
PATH="$tmp:$PATH" \
  REPO_ROOT="$fake_repo" \
  FIXTURE_VERSION="version_with_advisory.json" \
  FIXTURE_ADVISORY="advisory_high.json" \
  bash "$SCRIPT" >"$tmp/out_high.log" 2>&1
rc=$?
set -e
if [[ $rc -ne 0 ]] && grep -q "HIGH" "$tmp/out_high.log"; then
  assert_exit_code 0 "true"
else
  echo "Expected non-zero exit + HIGH in output. rc=$rc, log:" >&2
  cat "$tmp/out_high.log" >&2
  assert_exit_code 0 "false"
fi

# 2. Positive test: with no advisories, scanner exits 0.
test_start "scanner_passes_clean_deps"
set +e
PATH="$tmp:$PATH" \
  REPO_ROOT="$fake_repo" \
  FIXTURE_VERSION="version_clean.json" \
  bash "$SCRIPT" >"$tmp/out_clean.log" 2>&1
rc=$?
set -e
if [[ $rc -eq 0 ]] && grep -qi "clean" "$tmp/out_clean.log"; then
  assert_exit_code 0 "true"
else
  echo "Expected exit 0 + 'clean' in output. rc=$rc, log:" >&2
  cat "$tmp/out_clean.log" >&2
  assert_exit_code 0 "false"
fi

# 3. Exception test: with an exception entry for `NPM:examplepkg`,
#    even a HIGH advisory must NOT fail the scan.
cat >"$fake_repo/docs/security/DEPS_DEV_EXCEPTIONS.md" <<'EOF'
# deps.dev exceptions

`NPM:examplepkg` (expires 2099-12-31): test fixture — keep this entry in place for the unit test.
EOF

test_start "scanner_honors_exception"
set +e
PATH="$tmp:$PATH" \
  REPO_ROOT="$fake_repo" \
  FIXTURE_VERSION="version_with_advisory.json" \
  FIXTURE_ADVISORY="advisory_high.json" \
  bash "$SCRIPT" >"$tmp/out_excepted.log" 2>&1
rc=$?
set -e
if [[ $rc -eq 0 ]] && grep -q "excepted" "$tmp/out_excepted.log"; then
  assert_exit_code 0 "true"
else
  echo "Expected exit 0 + 'excepted' in output. rc=$rc, log:" >&2
  cat "$tmp/out_excepted.log" >&2
  assert_exit_code 0 "false"
fi

# 4. SARIF output: when DEPS_DEV_SARIF_OUT is set, the script must
#    produce a parseable SARIF file on findings.
rm -f "$fake_repo/docs/security/DEPS_DEV_EXCEPTIONS.md"
test_start "scanner_emits_sarif_on_findings"
set +e
PATH="$tmp:$PATH" \
  REPO_ROOT="$fake_repo" \
  FIXTURE_VERSION="version_with_advisory.json" \
  FIXTURE_ADVISORY="advisory_high.json" \
  DEPS_DEV_SARIF_OUT="$tmp/result.sarif" \
  bash "$SCRIPT" >"$tmp/out_sarif.log" 2>&1
rc=$?
set -e
if [[ -s "$tmp/result.sarif" ]] &&
  python3 -c "import json,sys; d=json.load(open(sys.argv[1])); sys.exit(0 if d.get('version')=='2.1.0' else 1)" \
    "$tmp/result.sarif" 2>/dev/null; then
  assert_exit_code 0 "true"
else
  echo "Expected SARIF file with version 2.1.0. rc=$rc" >&2
  [[ -f "$tmp/result.sarif" ]] && cat "$tmp/result.sarif" >&2
  assert_exit_code 0 "false"
fi

# scan [VAR=value...]: scan the fixture repo on the canned API; sets rc, out.
scan() {
  rc=0
  out="$(env PATH="$tmp:$PATH" REPO_ROOT="$fake_repo" "$@" bash "$SCRIPT" 2>&1)" || rc=$?
}
for sev in CRITICAL MEDIUM LOW UNRATED; do
  printf '{"severity": [{"type": "%s"}]}\n' "$sev" >"$mirror/$sev.json"
done

test_start "the_threshold_decides_which_severity_fails"
scan FIXTURE_ADVISORY=CRITICAL.json DEPS_DEV_SEVERITY_THRESHOLD=CRITICAL
assert_equals "1" "$rc" "CRITICAL fails even the highest threshold"
scan DEPS_DEV_SEVERITY_THRESHOLD=CRITICAL
assert_equals "0" "$rc" "HIGH does not"
scan FIXTURE_ADVISORY=MEDIUM.json
assert_equals "0" "$rc" "MEDIUM passes the default, HIGH"
scan FIXTURE_ADVISORY=MEDIUM.json DEPS_DEV_SEVERITY_THRESHOLD=MODERATE
assert_equals "1" "$rc" "and fails MODERATE, another name for MEDIUM"
scan FIXTURE_ADVISORY=LOW.json DEPS_DEV_SEVERITY_THRESHOLD=MEDIUM
assert_equals "0" "$rc" "LOW passes MEDIUM"
scan FIXTURE_ADVISORY=LOW.json DEPS_DEV_SEVERITY_THRESHOLD=LOW
assert_equals "1" "$rc" "and fails LOW"
assert_contains "::error::1 dep(s) flagged at or above LOW." "$out" "the error counts them"
scan FIXTURE_ADVISORY=UNRATED.json DEPS_DEV_SEVERITY_THRESHOLD=LOW
assert_equals "0" "$rc" "a rating it does not know is below them all"

test_start "python_and_actions_dependencies_are_scanned"
printf '[project]\ndependencies = ["requests[socks]>=2.28.0,<3", "flask==3.0.1", "unpinned"]\n' >"$fake_repo/pyproject.toml"
printf 'steps:\n  - uses: actions/checkout@%s # v4.2.2\n  - uses: actions/cache@v4\n' \
  "0123456789abcdef0123456789abcdef01234567" >"$fake_repo/.github/workflows/ci.yml"
printf 'steps: []\n' >"$fake_repo/.github/workflows/none.yml"
scan DEPS_DEV_SEVERITY_THRESHOLD=HIGH
assert_equals "1" "$rc" "each has the HIGH advisory"
assert_contains "GITHUB_ACTIONS actions/checkout 4.2.2 → GHSA-xxxx-yyyy-zzzz" "$out" "an action pinned by hash, under its version"
assert_not_contains "actions/cache" "$out" "one with no hash has no exact version to ask for"
if python3 -c 'import tomllib' 2>/dev/null || python3 -c 'import tomli' 2>/dev/null; then
  assert_contains "PYPI requests 2.28.0 → GHSA-xxxx-yyyy-zzzz" "$out" "a Python range is asked at its lower bound"
  assert_contains "PYPI flask 3.0.1 → " "$out" "a pinned one at its version"
  assert_contains "Scanned 4 direct dependencies." "$out" "one with no version is left out"
else
  echo "  (this python3 reads no TOML: pyproject.toml not checked)"
fi

test_start "an_answer_that_is_not_json_flags_nothing"
echo "<html>busy</html>" >"$mirror/busy.html"
scan FIXTURE_VERSION=busy.html
assert_not_contains "::warning::deps.dev advisory" "$out" "no advisory is made up"
scan FIXTURE_ADVISORY=busy.html
assert_not_contains "::warning::deps.dev advisory" "$out" "nor a severity"

test_start "a_missing_tool_is_named"
out="$(PATH="$(path_without "$tmp/nojq" jq)" REPO_ROOT="$fake_repo" bash "$SCRIPT" 2>&1)" || true
assert_contains "::warning::check-deps-dev: jq not available" "$out" "nothing was scanned, and the log says why"
assert_not_contains "clean" "$out" "it is not called clean"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
