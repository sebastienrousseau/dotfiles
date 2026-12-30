// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package built

import (
	"path/filepath"
	"strings"
	"testing"
)

// stopped is a test whose end can be seen.
type stopped struct {
	testing.TB
	why string
}

func (s *stopped) Fatalf(format string, _ ...any) { s.why = format }

func TestACommandThatDoesNotBuildEndsItsTest(t *testing.T) {
	s := &stopped{TB: t}
	Command(s, filepath.Join(t.TempDir(), "program"), "./no-such-folder")
	if !strings.HasPrefix(s.why, "build ") {
		t.Fatal("the test went on")
	}
}
