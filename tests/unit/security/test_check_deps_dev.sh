#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# tools/ci/check-deps-dev.sh, the deps.dev advisory scan of the direct
# dependencies: which severity fails, what it says it could not check, and
# that an API that does not answer is never "clean".
#
# curl is a stub that answers as deps.dev v3 did on 2026-12-28: an advisory
# has a cvss3Score and no severity, and what it does not know is a 404. The
# scan used to read a "severity" that no answer has, so it could not fail.
#
# Regression for: GH-877
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-deps-dev.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/deps-dev-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK"
REPO="$WORK/repo" API="$WORK/api"
mkdir -p "$REPO/.github/workflows" "$REPO/docs/security" "$API" "$WORK/stub"

# The stub serves $API/<last part of the URL path, or package@version>, with
# status 404 when there is no such file, 503 when the file says so.
cat >"$WORK/stub/curl" <<'EOF'
#!/usr/bin/env bash
[[ -z "${OFFLINE:-}" ]] || { echo "curl: (6) Could not resolve host" >&2; exit 6; }
while (($#)); do
  case "$1" in
    -o) out="$2"; shift ;;
    -w | --max-time | --retry) shift ;;
    http*) url="$1" ;;
  esac
  shift
done
echo "$url" >>"$URLS"
case "$url" in
  */versions/*) f="${url#*/packages/}"; f="${f%%/*}@${url##*/}" ;;
  *) f="${url##*/}" ;;
esac
if [[ ! -f "$API/$f" ]]; then
  echo "not found" >"$out"
  printf 404
elif [[ "$(cat "$API/$f")" == 503 ]]; then
  echo "<html>busy</html>" >"$out"
  printf 503
else
  cp "$API/$f" "$out"
  printf 200
fi
EOF
chmod +x "$WORK/stub/curl"

# version PACKAGE@VERSION ID...: what the API lists for it.
version() {
  local file="$1" id keys=""
  shift
  for id in "$@"; do keys="$keys${keys:+,}{\"id\":\"$id\"}"; done
  printf '{"versionKey":{"system":"NPM"},"isDefault":false,"licenses":["MIT"],"advisoryKeys":[%s]}\n' "$keys" >"$API/$file"
}
# advisory ID [SCORE]: an advisory with that CVSS v3 score, or with none.
advisory() {
  printf '{"advisoryKey":{"id":"%s"},"title":"t","aliases":[]%s}\n' "$1" "${2:+,\"cvss3Score\":$2,\"cvss3Vector\":\"CVSS:3.1/AV:N\"}" >"$API/$1"
}
# scan [VAR=value...]: scan $REPO; sets rc and out.
scan() {
  rc=0
  : >"$WORK/urls"
  out="$(env PATH="$WORK/stub:$PATH" URLS="$WORK/urls" API="$API" REPO_ROOT="$REPO" "$@" bash "$CHECK" 2>&1)" || rc=$?
}

printf '{"dependencies":{"examplepkg":"^1.2.3"}}\n' >"$REPO/package.json"
version examplepkg@1.2.3 GHSA-1

test_start "the_cvss_score_decides_the_severity"
# score, severity, the lowest threshold that lets it pass ("-": none)
while read -r score name passes; do
  advisory GHSA-1 "$score"
  scan DEPS_DEV_SEVERITY_THRESHOLD="$name"
  assert_equals "1" "$rc" "$score fails the threshold $name"
  assert_contains "NPM:examplepkg@1.2.3 :: GHSA-1 ($name)" "$out" "and is reported as $name"
  [[ "$passes" == - ]] && continue
  scan DEPS_DEV_SEVERITY_THRESHOLD="$passes"
  assert_equals "0" "$rc" "it passes $passes"
done <<'EOF'
9.8 CRITICAL -
9 CRITICAL -
8.9 HIGH CRITICAL
7.0 HIGH CRITICAL
6.9 MEDIUM HIGH
4 MEDIUM HIGH
3.9 LOW MEDIUM
0.1 LOW MEDIUM
EOF

test_start "the_default_threshold_is_high"
advisory GHSA-1 7.2
scan
assert_equals "1" "$rc" "7.2 fails"
assert_contains "::error::1 advisories at or above HIGH:" "$out" "the error counts it"
advisory GHSA-1 5.3
scan
assert_equals "0" "$rc" "5.3 passes"
assert_contains "deps.dev validation: clean." "$out" "as clean"
scan DEPS_DEV_SEVERITY_THRESHOLD=MODERATE
assert_equals "1" "$rc" "and fails MODERATE, another name for MEDIUM"

advisory GHSA-1 0.1
scan DEPS_DEV_SEVERITY_THRESHOLD=BOGUS
assert_equals "1" "$rc" "a misspelt threshold lets nothing pass"

test_start "a_severity_that_cannot_be_told_is_a_finding"
for score in "" 0; do
  advisory GHSA-1 "$score"
  scan DEPS_DEV_SEVERITY_THRESHOLD=CRITICAL
  assert_equals "1" "$rc" "a score of '${score:-none}' fails even the highest threshold"
  assert_contains "GHSA-1 (UNKNOWN)" "$out" "and says it is not known"
done
rm "$API/GHSA-1"
scan DEPS_DEV_SEVERITY_THRESHOLD=CRITICAL
assert_equals "1" "$rc" "so does an advisory deps.dev lists and has no page for"

test_start "one_of_several_advisories_is_enough"
advisory GHSA-1 2.0
advisory GHSA-2 8.1
version examplepkg@1.2.3 GHSA-1 GHSA-2
scan
assert_equals "1" "$rc" "the second is HIGH"
assert_contains "GHSA-2 (HIGH)" "$out" "and named"
assert_not_contains "GHSA-1 (" "$out" "the first is below the threshold"

test_start "an_exception_is_honoured"
printf '# exceptions\n\n`NPM:examplepkg` (expires 2099-12-31): test fixture.\n' >"$REPO/docs/security/DEPS_DEV_EXCEPTIONS.md"
scan
assert_equals "0" "$rc" "the scan passes"
assert_contains "skip NPM:examplepkg@1.2.3 (excepted)" "$out" "and says what it skipped"
assert_equals "" "$(cat "$WORK/urls")" "nothing is asked"
rm "$REPO/docs/security/DEPS_DEV_EXCEPTIONS.md"

test_start "no_answer_is_not_clean"
scan OFFLINE=1
assert_equals "3" "$rc" "an API that cannot be reached exits 3"
assert_contains "::error::the scan is not complete; no usable answer for:" "$out" "and says so"
assert_contains "NPM:examplepkg@1.2.3" "$out" "naming the dependency"
assert_not_contains "clean" "$out" "it is not called clean"
echo 503 >"$API/examplepkg@1.2.3"
scan
assert_equals "3" "$rc" "so does a server error"
echo "<html>maintenance</html>" >"$API/examplepkg@1.2.3"
scan
assert_equals "3" "$rc" "and a page that is not JSON"
version examplepkg@1.2.3 GHSA-1
echo 503 >"$API/GHSA-1"
scan DEPS_DEV_SARIF_OUT="$WORK/partial.sarif"
assert_equals "3" "$rc" "an advisory that cannot be read is not dropped"
assert_contains "NPM:examplepkg@1.2.3 :: GHSA-1" "$out" "but named"
assert_file_not_exists "$WORK/partial.sarif" "a partial report is not written: uploaded, it would close open alerts"

test_start "without_a_work_directory_nothing_is_scanned"
scan TMPDIR="$WORK/none"
assert_equals "3" "$rc" "it is not a clean scan"

test_start "a_finding_counts_more_than_a_missing_answer"
version examplepkg@1.2.3 GHSA-1 GHSA-2
scan
assert_equals "1" "$rc" "the finding decides the status"
assert_contains "the scan is not complete" "$out" "and the gap is still shown"

test_start "a_dependency_deps_dev_does_not_know_is_counted"
rm "$API/examplepkg@1.2.3"
scan
assert_equals "0" "$rc" "a 404 is not an error"
assert_contains "Scanned 1 direct dependencies: 0 checked with deps.dev, 1 not covered by it." "$out" "the count is printed"
assert_contains "  NPM:examplepkg@1.2.3" "$out" "with its name"
assert_contains "deps.dev validation: nothing was checked." "$out" "and none checked is not clean"

test_start "python_and_actions_dependencies_are_read"
version examplepkg@1.2.3
printf 'steps:\n  - uses: actions/checkout@%s # v4.2.2\n  - uses: actions/cache@v4\n' \
  "0123456789abcdef0123456789abcdef01234567" >"$REPO/.github/workflows/ci.yml"
printf 'steps: []\n' >"$REPO/.github/workflows/none.yml"
scan
assert_equals "0" "$rc" "deps.dev has no GitHub Actions: they do not fail"
assert_contains "Scanned 2 direct dependencies: 1 checked with deps.dev, 1 not covered by it." "$out" "they are counted"
assert_contains "  GITHUB_ACTIONS:actions/checkout@4.2.2" "$out" "an action pinned by hash, under its version"
if python3 -c 'import tomllib' 2>/dev/null || python3 -c 'import tomli' 2>/dev/null; then
  printf '[project]\ndependencies = ["requests[socks]>=2.28.0,<3", "flask==3.0.1", "loose"]\n' >"$REPO/pyproject.toml"
  version requests@2.28.0 GHSA-2
  scan
  assert_equals "1" "$rc" "a Python dependency is judged too"
  assert_contains "PYPI:requests@2.28.0 :: GHSA-2 (HIGH)" "$out" "a range at its lower bound"
  assert_contains "  PYPI:flask@3.0.1" "$out" "one deps.dev does not know is listed"
  assert_contains "  PYPI:loose@?" "$out" "and so is one with no version"
  rm "$REPO/pyproject.toml"
else
  echo "  (this python3 reads no TOML: pyproject.toml not checked)"
fi

test_start "a_manifest_that_cannot_be_read_is_not_clean"
echo '{"dependencies":' >"$REPO/package.json"
scan
assert_equals "3" "$rc" "broken JSON exits 3"
assert_contains "npm: its manifest could not be read" "$out" "and names the manifest"

test_start "the_sarif_report"
printf '{"devDependencies":{"@scope/pkg":"~2.0.0"}}\n' >"$REPO/package.json"
version %40scope%2Fpkg@2.0.0 GHSA-2
scan DEPS_DEV_SARIF_OUT="$WORK/result.sarif"
assert_equals "1" "$rc" "a scoped development dependency is scanned"
assert_equals "2.1.0|deps-dev-advisory|NPM:@scope/pkg@2.0.0 :: GHSA-2 (HIGH)" \
  "$(jq -r '"\(.version)|\(.runs[0].results[0].ruleId)|\(.runs[0].results[0].message.text)"' "$WORK/result.sarif")" \
  "the report has the finding"

test_start "a_missing_tool_exits_2"
bare="$(path_without "$WORK/bare" jq curl python3)"
for tool in jq curl python3; do
  for t in jq curl python3; do ln -sf "$(command -v "$t")" "${bare:?}/$t"; done
  rm "${bare:?}/$tool"
  rc=0
  out="$(PATH="$bare" REPO_ROOT="$REPO" bash "$CHECK" 2>&1)" || rc=$?
  assert_equals "2|::error::check-deps-dev: $tool not available; nothing was scanned." "$rc|$out" "without $tool"
done
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'deps-dev.*')" "no work folder is left"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
