#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tools/docs/gen_ci_systems.py writes the table of the systems CI runs on from
# the workflows: hosted runners, containers and WSL. A stale page fails, and so
# does a runner the script does not know.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_ci_systems.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ci-systems.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

test_start "the_pages_are_current"
rc=0
python3 "$GEN" --check || rc=$?
assert_equals "0" "$rc" "run python3 tools/docs/gen_ci_systems.py after a workflow changes its runners"

# A copy of the workflows and pages, to change.
mkdir -p "$WORK/.github" "$WORK/docs/reference" "$WORK/docs/manual/05-appendices"
cp -R "$REPO_ROOT/.github/workflows" "$WORK/.github/workflows"
PAGE="$WORK/docs/reference/SUPPORT_MATRIX.md"
for page in docs/reference/SUPPORT_MATRIX.md docs/manual/05-appendices/A-platform-matrix.md; do
  printf '<!-- BEGIN GENERATED: tools/docs/gen_ci_systems.py -->\n<!-- END GENERATED -->\nafter\n' >"$WORK/$page"
done
# job NAME RUNS_ON...: one more job in ci.yml.
job() { printf '  %s:\n    runs-on: %s\n' "$1" "$2" >>"$WORK/.github/workflows/ci.yml"; }

test_start "a_new_system_reaches_the_table"
rc=0
python3 "$GEN" --root "$WORK" --check 2>/dev/null || rc=$?
assert_equals "1" "$rc" "a page without the table is stale"
job added windows-11-arm
printf '  # runs-on: macos-99\n        image: fedora:99@sha256:0\n' >>"$WORK/.github/workflows/ci.yml"
python3 "$GEN" --root "$WORK"
assert_file_contains "$PAGE" '| Windows 11 | aarch64 | `ci.yml` |' "a hosted runner"
assert_file_contains "$PAGE" '| Fedora 99 | x86_64 | `ci.yml` | None |' "a container"
assert_file_contains "$PAGE" '| WSL2 (Ubuntu 24.04) | x86_64 |' "WSL"
assert_file_contains "$PAGE" 'after' "the rest of the page stays"
rc=0
python3 "$GEN" --root "$WORK" --check || rc=$?
assert_equals "0" "$rc" "and then the page is current"

test_start "an_unknown_runner_is_refused"
job later ubuntu-99.04
out="$(python3 "$GEN" --root "$WORK" 2>&1)" && rc=0 || rc=$?
assert_equals "1:gen_ci_systems: add the runner 'ubuntu-99.04' to RUNNERS" "$rc:$out" "it says what to add"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
