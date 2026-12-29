//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"testing"

	"golang.org/x/sys/unix"

	"github.com/sebastienrousseau/dot-core/internal/failing"
	"github.com/sebastienrousseau/dot-core/protocol"
)

func TestHelloNeverAnnouncesAFileItCouldNotWrite(t *testing.T) {
	wrote := false
	for n, failed := 1, 0; failed != failing.None; n++ {
		stage := t.TempDir()
		t.Setenv("DOT_STAGE_ROOT", stage)
		var answer any
		var err error
		err, failed = failing.Nth(stage, n, false, func() error {
			answer, err = materialize(protocol.Value(protocol.Materialize{Stage: stage}))
			return err
		})
		if failed == unix.SYS_WRITE {
			wrote = true
			if err == nil {
				t.Fatal("a file that was not written was announced:", answer)
			}
		}
	}
	if !wrote {
		t.Fatal("no write failed, so nothing was asked")
	}
}
