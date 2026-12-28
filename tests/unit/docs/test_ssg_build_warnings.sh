#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/docs/ssg-build.py denies ssg's warnings: ssg itself exits 0 whatever it
# finds. A stub ssg prints the messages and writes the report under test.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t ssg-warnings.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/out"
cat >"$WORK/ssg" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >"$STUB_DIR/args"
cat "$STUB_DIR/messages"
exit "${STUB_RC:-0}"
EOF
chmod +x "$WORK/ssg"

# build MESSAGE [QUALITY_GATE_ISSUE]: sets B_RC and B_OUT.
build() {
  printf '%s\n' "$1" >"$WORK/messages"
  rm -f "$WORK/out/quality-gate-report.json"
  [[ -z "${2:-}" ]] ||
    printf '{"pillars":{"8. Links":{"pass":false,"issues":["%s"]}}}\n' "$2" >"$WORK/out/quality-gate-report.json"
  B_OUT="$(STUB_DIR="$WORK" python3 "$REPO_ROOT/tools/docs/ssg-build.py" "$WORK/ssg" "$WORK" 2>&1)"
  B_RC=$?
}

test_start "ssg_build_passes_a_clean_build_silently"
build "[INFO ssg::core] built 3 pages"
assert_equals "0:" "$B_RC:$B_OUT" "no warning, no output"
assert_equals "build -f $WORK/ssg.toml --verbose" "$(cat "$WORK/args")" "ssg runs verbosely: it hides its warnings otherwise"

test_start "ssg_build_fails_on_a_warning"
build "[WARN ssg::plugins_group::accessibility] [a11y] AI/index.html has a link without text"
assert_equals "1" "$B_RC" "an unknown warning fails the build"
assert_contains "[a11y] AI/index.html has a link without text" "$B_OUT" "and is shown"

test_start "ssg_build_allows_a_known_false_warning"
build "[WARN frontmatter_gen] Potential path traversal detected: | cd ../.. | up |"
assert_equals "0" "$B_RC" "a listed false warning does not"

test_start "ssg_build_fails_on_a_quality_gate_issue"
build "[WARN ssg::core] [audit] Quality Gate: 9/10 pillars passed across 3 pages (1 issues)" "guide/index.html: broken link /nope/"
assert_equals "1" "$B_RC" "the summary is allowed, the issue behind it is not"
assert_contains "guide/index.html: broken link /nope/" "$B_OUT" "the issue is shown"

test_start "ssg_build_allows_the_known_false_finding"
build "" "AI/index.html: SRI mismatch for /theme-init.4bc24dbc.js"
assert_equals "0" "$B_RC" "finalize-site.py checks the published file instead"

test_start "ssg_build_keeps_the_exit_code_of_a_failed_build"
STUB_RC=3 build "cannot read the content folder"
assert_equals "3" "$B_RC" "ssg's own code"
assert_contains "cannot read the content folder" "$B_OUT" "and its output"

test_start "ssg_build_usage"
python3 "$REPO_ROOT/tools/docs/ssg-build.py" only-one >/dev/null 2>&1
assert_equals "64" "$?" "wrong arguments are EX_USAGE"

test_summary
