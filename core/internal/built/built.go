// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

// Package built builds our commands for tests that run them as a person does.
package built

import (
	"os"
	"os/exec"
	"testing"
)

// Command builds the package in the folder source as the program output. When
// tools/ci/go-coverage.sh runs the tests, it writes down which of its lines
// ran, and those count beside the ones that the tests ran themselves.
func Command(t testing.TB, output, source string) {
	t.Helper()
	args := []string{"build", "-o", output}
	if dir := os.Getenv("DOT_GO_COVERAGE"); dir != "" {
		t.Setenv("GOCOVERDIR", dir) // go test gives us another
		args = append(args, "-covermode=atomic", "-coverpkg=github.com/sebastienrousseau/dot-core/...")
	}
	if b, err := exec.Command("go", append(args, source)...).CombinedOutput(); err != nil {
		t.Fatalf("build %s: %s %v", source, b, err)
	}
}
