// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"path/filepath"
	"strings"
	"testing"
)

func TestSandboxRefusesAWrongArgumentCount(t *testing.T) {
	for _, args := range [][]string{nil, {"one"}, {"one", "two", "three"}} {
		if err := run(args); err == nil {
			t.Fatal("invalid internal invocation accepted")
		}
	}
}

func TestSandboxRefusesAPluginThatIsNotThere(t *testing.T) {
	missing := filepath.Join(t.TempDir(), "missing")
	if err := run([]string{missing, missing}); err == nil || !strings.HasPrefix(err.Error(), "DOT_E_") {
		t.Fatal("got error", err)
	}
}
