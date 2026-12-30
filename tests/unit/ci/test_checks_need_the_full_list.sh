#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: behavioural
#
# A CI check that could not list every file must fail. Each case plants a
# fault in a file named zz-bad, then runs the check three times: with the real
# tool, which finds the fault; with one that leaves the fault out and stops
# with an error; and with one that is not there.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/full-list.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
REAL_GREP="$(type -P grep)"

# broken_tool TOOL: a TOOL first on PATH in $WORK/half that stops halfway, and
# one in $WORK/none that fails as a missing one does. It ends at once if it
# should ever start itself.
broken_tool() {
  rm -rf "${WORK:?}/half" "${WORK:?}/none"
  mkdir -p "$WORK/half" "$WORK/none"
  cat >"$WORK/half/$1" <<SH
#!/bin/sh
[ -z "\${IN_STUB:-}" ] || exit 99
export IN_STUB=1
"$(type -P "$1")" "\$@" | "$REAL_GREP" -v zz-bad
exit 2
SH
  printf '#!/bin/sh\nexit 127\n' >"$WORK/none/$1"
  chmod +x "$WORK/half/$1" "$WORK/none/$1"
}

# run_check BIN CHECK: CHECK with ARGS from the tree, with BIN first on PATH.
# Sets RC and OUT.
ARGS=()
run_check() {
  RC=0
  OUT="$(cd "$TREE" && PATH="$1:$WORK/go:$PATH" REPO_ROOT="$TREE" \
    bash "tools/ci/$2" ${ARGS[@]+"${ARGS[@]}"} 2>&1 </dev/null)" || RC=$?
}

# go: a stand-in that finds a fault in any module with a zz-bad file.
mkdir -p "$WORK/go"
printf '#!/bin/sh\nset -- *zz-bad*\n[ ! -e "$1" ]\n' >"$WORK/go/go"
chmod +x "$WORK/go/go"

# tree CHECK: a repository that holds a link to CHECK, and nothing wrong.
tree() {
  TREE="$WORK/tree-${1%.sh}"
  mkdir -p "$TREE/tools/ci" "$TREE/security" "$TREE/tests" "$TREE/fuzz" "$TREE/prefix" "$TREE/.github/workflows"
  ln -sf "$REPO_ROOT/tools/ci/$1" "$TREE/tools/ci/$1"
  printf '%064d  https://example.invalid/i.sh\n' 0 >"$TREE/security/remote-installers.sha256"
  printf 'linux\tnu is not installed\n' >"$TREE/tests/allowed-skips.tsv"
  printf 'func FuzzGood(f *testing.F) {}\n' >"$TREE/fuzz/good_test.go"
  printf 'dot\n' | tee "$TREE/prefix/dot" >"$TREE/fixture"
  printf 'on: push\n' | tee "$TREE/.github/workflows/ci.yml" >"$TREE/.github/workflows/security-enhanced.yml"
  git -C "$TREE" init -q
}

# needs_all CHECK TOOL FILE LINES [NAME]: the case above, with the fault LINES
# in FILE; the check names NAME (zz-bad).
needs_all() {
  local check="$1" tool="$2" file="$3" name="${5:-zz-bad}"
  test_start "${check%.sh}_with_a_broken_$tool"
  type -P "$tool" >/dev/null || {
    test_skip "$tool is not installed"
    return 0
  }
  tree "$check"
  mkdir -p "$TREE/$(dirname "$file")"
  printf '%s\n' "$4" >"$TREE/$file"
  git -C "$TREE" add -A
  broken_tool "$tool"
  mkdir -p "$WORK/empty"
  run_check "$WORK/empty" "$check"
  assert_equals "1" "$RC" "with $tool whole, the fault is found"
  assert_contains "$name" "$OUT" "and named"
  run_check "$WORK/half" "$check"
  assert_equals "2" "$RC" "a $tool that stops halfway fails the check"
  assert_contains "not complete" "$OUT" "and the check says so"
  run_check "$WORK/none" "$check"
  assert_equals "2" "$RC" "so does a $tool that is missing"
}

needs_all check-copyright-headers.sh rg zz-bad.sh 'echo no header'
needs_all check-dangerous-chmod.sh grep zz-bad.sh 'chmod 777 f'
needs_all check-insecure-tls.sh grep zz-bad.sh 'curl -k https://example.invalid'
needs_all check-regression-traceability.sh git tests/regression/zz-bad.sh 'true'
needs_all check-remote-installers.sh rg zz-bad.sh 'curl https://example.invalid/x | sh'
needs_all check-shell-preamble.sh git zz-bad.sh '#!/usr/bin/env bash'
needs_all check-unpinned-installs.sh find install/run_zz-bad.sh 'go install x@latest'
needs_all lint-reusable-pins.sh find .github/workflows/zz-bad.yml '    uses: a/b/.github/workflows/c.yml@main'
needs_all lint-reusable-pins.sh grep .github/workflows/zz-bad.yml '    uses: a/b/.github/workflows/c.yml@main'
needs_all guard-gitleaks-checkout.sh grep .github/workflows/ci.yml '- uses: gitleaks/gitleaks-action@v2 # zz-bad' ci.yml:1
ARGS=(fuzz)
needs_all check-fuzz-harness-self-contained.sh grep fuzz/zz-bad_test.go 'func FuzzBad(f *testing.F) {}'
ARGS=(prefix fixture)
needs_all check-install-tree.sh find prefix/zz-bad 'not in the fixture'
ARGS=(log linux)
needs_all check-test-skips.sh sed log 'SKIP: zz-bad'
needs_all check-test-skips.sh grep log 'SKIP: zz-bad'

print_summary
