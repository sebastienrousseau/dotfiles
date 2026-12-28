#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The "Generate SBOM diff" step of sbom-diff.yml, run on small SBOMs. Syft adds
# an entry for the folder it scanned, base or pr, and lists an action once for
# each use: neither is a change of packages.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/sbom-diff.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
STEP_DIR="$WORK/step"
mkdir -p "$STEP_DIR" "$WORK/run"
cd "$WORK/run" || exit 1

# sbom FOLDER NAME@VERSION...: what Syft writes for that folder.
sbom() {
  local folder="$1" package
  shift
  {
    printf '{"packages":[{"SPDXID":"SPDXRef-DocumentRoot-Directory-%s","name":"%s"}' "$folder" "$folder"
    for package in "$@"; do
      printf ',{"SPDXID":"SPDXRef-Package-%s","name":"%s","versionInfo":"%s"}' "$RANDOM" "${package%@*}" "${package#*@}"
    done
    printf ']}\n'
  } >"$folder-sbom.spdx.json"
}
diff_step() {
  : >"$STEP_DIR/output"
  workflow_step "$REPO_ROOT/.github/workflows/sbom-diff.yml" generate-sbom "Generate SBOM diff"
}
# value NAME: an output of the step.
value() { sed -n "s/^$1=//p" "$STEP_DIR/output"; }

test_start "sbom_diff_ignores_the_folder_and_repeated_uses"
sbom base actions/checkout@3d3c42e5 step-security/harden-runner@a0aec960
sbom pr actions/checkout@3d3c42e5 actions/checkout@3d3c42e5 step-security/harden-runner@a0aec960
diff_step
assert_equals "0" "$RC" "it runs: $OUT"
assert_equals "0 0" "$(value added) $(value removed)" "nothing changed"
assert_file_contains "$STEP_DIR/output" "No package changes detected" "and the comment says so"

test_start "sbom_diff_reports_a_new_version_once"
sbom pr actions/checkout@3d3c42e5 step-security/harden-runner@ffffffff step-security/harden-runner@ffffffff
diff_step
assert_equals "1 1" "$(value added) $(value removed)" "one in, one out"
assert_equals "step-security/harden-runner@ffffffff" "$(cat added-packages.txt)" "the new version"
assert_equals "step-security/harden-runner@a0aec960" "$(cat removed-packages.txt)" "and the old one"

test_start "sbom_diff_cuts_a_long_list"
many=()
for i in $(seq 1 60); do many+=("package$i@1"); done
sbom pr actions/checkout@3d3c42e5 step-security/harden-runner@a0aec960 "${many[@]}"
diff_step
assert_equals "60 0" "$(value added) $(value removed)" "all are counted"
assert_file_contains "$STEP_DIR/output" "... and 10 more" "and 50 shown"

print_summary
