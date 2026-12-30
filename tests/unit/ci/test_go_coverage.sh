#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-needs: go
# tools/ci/go-coverage.sh over a small Go module: a statement counts when any
# package's test ran it, and when a command did that a test had built.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-go-coverage.XXXXXX")" && pwd -P)"
trap 'chmod -R u+w "${WORK:?}"; rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" TMPDIR="$WORK/tmp" GOPROXY=off GOFLAGS=-mod=mod GOTOOLCHAIN=local
unset GOROOT # of a Go that this home does not choose
mkdir -p "$HOME" "$TMPDIR" "$WORK/module/lib" "$WORK/module/cmd"

coverage() {
  RC=0
  OUT="$(cd "$WORK" && bash "$REPO_ROOT/tools/ci/go-coverage.sh" "$@" 2>&1)" || RC=$?
}

test_start "coverage_needs_a_module_and_a_file_to_write"
coverage module
assert_equals "2|Usage: tools/ci/go-coverage.sh MODULE_DIR PROFILE [GO_TEST_ARG...]" "$RC|$OUT" "one word is a usage error"

if ! go version >/dev/null 2>&1; then
  test_start "statements_count_whoever_ran_them"
  test_skip "Go is not installed"
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit "$((TESTS_FAILED > 0))"
fi

cd "$WORK/module" || exit 1
printf 'module example.invalid/m\n\ngo 1.23\n' >go.mod
cat >lib/lib.go <<'END_GO'
package lib

func Used() int { return 1 }

func Called() int { return 2 }

func Unused() int { return 3 }
END_GO
cat >cmd/main.go <<'END_GO'
package main

import "example.invalid/m/lib"

func main() {
	println(lib.Used())
}
END_GO
cat >cmd/main_test.go <<'END_GO'
package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"

	"example.invalid/m/lib"
)

func TestTheOtherPackage(t *testing.T) {
	if lib.Called() != 2 {
		t.Fatal("not two")
	}
}

func TestTheProgram(t *testing.T) {
	t.Setenv("GOCOVERDIR", os.Getenv("DOT_GO_COVERAGE"))
	program := filepath.Join(t.TempDir(), "program")
	if b, err := exec.Command("go", "build", "-covermode=atomic", "-coverpkg=example.invalid/m/...", "-o", program, ".").CombinedOutput(); err != nil {
		t.Fatal(string(b))
	}
	if err := exec.Command(program).Run(); err != nil || os.Getenv("BROKEN") != "" {
		t.Fatal("the program failed")
	}
}
END_GO

# counted: the functions of the profile with how much of them ran.
counted() { go tool cover -func="$1" | awk '$1 != "total:" { print $(NF - 1), $NF }' | LC_ALL=C sort; }

test_start "statements_count_whoever_ran_them"
coverage module cov.out -count=1
assert_equals "0" "$RC" "the tests pass"
assert_equals "Called 100.0%
Unused 0.0%
Used 100.0%
main 100.0%" "$(counted "$WORK/cov.out")" "in another package, in the program alone, or nowhere"
assert_equals "" "$(ls -A "$TMPDIR" | grep go-coverage)" "and nothing is left behind"

test_start "a_failing_go_test_fails_the_coverage_run"
rm -f "$WORK/cov.out"
BROKEN=1 coverage module "$WORK/cov.out" -count=1
assert_equals "1" "$RC" "with its status"
assert_file_not_exists "$WORK/cov.out" "and without a figure"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
