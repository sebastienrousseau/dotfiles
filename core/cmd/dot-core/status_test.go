//go:build darwin || linux

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"errors"
	"os/exec"
	"path/filepath"
	"testing"

	"github.com/sebastienrousseau/dot-core/internal/built"
)

func TestARefusalIsOneLineAndStatusOne(t *testing.T) {
	for _, c := range []struct{ source, want string }{
		{".", "DOT_E_PROTOCOL: unknown command \"wash\"\n"},
		{"../dot-hello", "DOT_E_PROTOCOL: header\n"},
		{"../dot-sandbox", "DOT_E_POLICY: internal sandbox requires exact plugin and stage paths\n"},
	} {
		t.Run(filepath.Base(c.source), func(t *testing.T) {
			program := filepath.Join(t.TempDir(), "program")
			built.Command(t, program, c.source)
			out, err := exec.Command(program, "wash").Output()
			var exit *exec.ExitError
			if !errors.As(err, &exit) || exit.ExitCode() != 1 || string(exit.Stderr) != c.want || len(out) != 0 {
				t.Fatalf("got %v with %q, and said %q", err, out, exit.Stderr)
			}
		})
	}
}
