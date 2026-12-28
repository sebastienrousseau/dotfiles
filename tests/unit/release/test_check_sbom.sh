#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# tools/release/check-sbom.py accepts a small good CycloneDX and SPDX file and
# refuses each of them with one thing wrong. The files have the shape of the
# ones Syft wrote for v0.2.576, which the check accepts as published.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-check-sbom.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
HASH="$(printf '%064d' 7)"

jq -n --arg hash "$HASH" '{bomFormat: "CycloneDX", specVersion: "1.7", version: 1,
  serialNumber: "urn:uuid:bc4f8986-625f-4c26-b0bd-e711df4ace94",
  metadata: {timestamp: "2026-12-28T12:57:18Z", component: {"bom-ref": "root", type: "file", name: "dot", version: "9.9.9"}},
  components: [{"bom-ref": "a", type: "library", name: "one", version: "1", hashes: [{alg: "SHA-256", content: $hash}]},
               {"bom-ref": "b", type: "library", name: "two"}],
  dependencies: [{ref: "a", dependsOn: ["b"]}]}' >"$WORK/cyclonedx.json"
jq -n '{spdxVersion: "SPDX-2.3", dataLicense: "CC0-1.0", SPDXID: "SPDXRef-DOCUMENT", name: "dotfiles",
  documentNamespace: "https://example.com/dotfiles-1",
  creationInfo: {created: "2026-12-28T12:57:18Z", creators: ["Tool: syft-1"]},
  packages: [{name: "dotfiles", SPDXID: "SPDXRef-root", versionInfo: "9.9.9", downloadLocation: "NOASSERTION"},
             {name: "one", SPDXID: "SPDXRef-one", versionInfo: "1", downloadLocation: "NOASSERTION"}],
  relationships: [{spdxElementId: "SPDXRef-DOCUMENT", relatedSpdxElement: "SPDXRef-root", relationshipType: "DESCRIBES"},
                  {spdxElementId: "SPDXRef-root", relatedSpdxElement: "SPDXRef-one", relationshipType: "CONTAINS"}]}' >"$WORK/spdx.json"

check() {
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/release/check-sbom.py" "$@" 2>&1)" || RC=$?
}

# refuses FORMAT CHANGE SAYING: the good file, changed by a jq program, fails.
refuses() {
  jq "$2" "$WORK/$1.json" >"$WORK/bad.json"
  check "$WORK/bad.json"
  assert_equals "1" "$RC" "$1 with $2"
  assert_contains "$3" "$OUT" "it says so"
}

test_start "good_files_pass"
check "$WORK/cyclonedx.json" "$WORK/spdx.json"
assert_equals "0" "$RC" "both formats: $OUT"

test_start "it_must_be_about_the_release"
check --name dot --version 9.9.9 "$WORK/cyclonedx.json"
assert_equals "0" "$RC" "CycloneDX names its subject"
check --name dotfiles --version 9.9.9 "$WORK/spdx.json"
assert_equals "0" "$RC" "SPDX describes its subject"
for file in cyclonedx spdx; do
  check --version 9.9.8 "$WORK/$file.json"
  assert_equals "1" "$RC" "$file: another release"
  assert_contains "9.9.9', not 9.9.8" "$OUT" "is named"
done

test_start "malformed_cyclonedx_is_refused"
refuses cyclonedx '.specVersion = "0.9"' "is unknown"
refuses cyclonedx 'del(.version)' "version is not a whole number"
refuses cyclonedx '.version = 0' "version is not a whole number"
refuses cyclonedx '.serialNumber = "7"' "serialNumber is not a urn:uuid"
refuses cyclonedx 'del(.metadata.timestamp)' "metadata.timestamp is not a date"
refuses cyclonedx '.metadata.timestamp = "2026-13-28T12:57:18Z"' "metadata.timestamp is not a date"
refuses cyclonedx '.components = []' "it lists no components"
refuses cyclonedx 'del(.components[0].name)' "a component has no name"
refuses cyclonedx '.components[0].type = "thing"' "one: type 'thing'"
refuses cyclonedx '.components[0].hashes[0].content = "abc"' "one: not a SHA-256"
refuses cyclonedx '.components[1]["bom-ref"] = "a"' "two components are a"
refuses cyclonedx '.dependencies[0].dependsOn = ["gone"]' "a relation names gone"
refuses cyclonedx '.dependencies[0].ref = "gone"' "a relation names gone"

test_start "malformed_spdx_is_refused"
refuses spdx '.spdxVersion = "SPDX-1.0"' "is unknown"
refuses spdx '.dataLicense = "MIT"' "dataLicense is not CC0-1.0"
refuses spdx '.SPDXID = "x"' "SPDXID is not SPDXRef-DOCUMENT"
refuses spdx 'del(.name)' "it has no name"
refuses spdx '.documentNamespace = "https://example.com/a#b"' "documentNamespace is not an address"
refuses spdx '.creationInfo.created = "yesterday"' "creationInfo.created is not a date"
refuses spdx '.creationInfo.creators = []' "names no creator"
refuses spdx '.packages = [] | .relationships = []' "it lists no packages"
refuses spdx 'del(.packages[1].name)' "a package has no name"
refuses spdx '.packages[1].SPDXID = "one"' "one: SPDXID 'one'"
refuses spdx 'del(.packages[1].downloadLocation)' "one: no downloadLocation"
refuses spdx '.packages[1].SPDXID = "SPDXRef-root"' "two entries are SPDXRef-root"
refuses spdx '.relationships[1].relatedSpdxElement = "SPDXRef-gone"' "a relation names SPDXRef-gone"

test_start "what_is_no_sbom_is_refused"
for text in "" "{" "[]" "{}" '{"bomFormat": "Other"}'; do
  printf '%s' "$text" >"$WORK/bad.json"
  check "$WORK/bad.json"
  assert_equals "1" "$RC" "'$text'"
done
check "$WORK/cyclonedx.json" "$WORK/absent.json"
assert_equals "1" "$RC" "a missing file, after a good one"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
