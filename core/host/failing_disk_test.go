//go:build linux && (amd64 || arm64)

// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package host

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"golang.org/x/sys/unix"

	"github.com/sebastienrousseau/dot-core/internal/failing"
	"github.com/sebastienrousseau/dot-core/transaction"
)

// TestMain puts the tests on a disk in memory. Name asked for by Go's testing
// package.
func TestMain(m *testing.M) {
	failing.MemoryDisk()
	os.Exit(m.Run())
}

// held is the content of a target, or "" when it is not there.
func held(t *testing.T, root, name string) string {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(root, name))
	if err != nil && !os.IsNotExist(err) {
		t.Fatal(err)
	}
	return string(b)
}

// settle does what the state of a root asks for.
func settle(t *testing.T, root string) {
	t.Helper()
	e, err := transaction.Open(root)
	must(t, err)
	defer e.Close()
	state, err := e.Status()
	must(t, err)
	if state == "ABANDONED" {
		must(t, e.DiscardAbandoned())
	} else {
		must(t, e.Recover(false))
	}
}

// TestARegistrationThatFailedIsReported: a plugin that was not read or written
// to its end is never one that "register" accepted.
func TestARegistrationThatFailedIsReported(t *testing.T) {
	matters := map[int]int{unix.SYS_READ: 0, unix.SYS_WRITE: 0, unix.SYS_FSYNC: 0}
	for n, failed := 1, 0; failed != failing.None; n++ {
		e := demoRoot(t)
		source := filepath.Join(filepath.Dir(e.Root.Name()), "plugin")
		must(t, os.WriteFile(source, []byte(goodScript().source()), 0700))
		var err error
		failed, err = failing.Nth(filepath.Dir(source), n, false, func() error { return Register(e, source) })
		e.Close()
		if _, ok := matters[failed]; ok {
			matters[failed]++
			if err == nil {
				t.Fatalf("call %d (system call %d) failed and nothing was said", n, failed)
			}
		}
	}
	for call, times := range matters {
		if times == 0 {
			t.Errorf("system call %d never failed, so nothing was asked", call)
		}
	}
}

// TestAFailingDiskLeavesBothTargetsOrNone fails each file call in turn from
// the registration to the end of the application. After it, the root can be
// opened and recovered, and holds both targets of the plugin or neither.
func TestAFailingDiskLeavesBothTargetsOrNone(t *testing.T) {
	source := filepath.Join(t.TempDir(), "plugin")
	must(t, os.WriteFile(source, []byte(goodScript().source()), 0700))
	refused, applied := 0, 0
	for n := 1; ; n++ {
		e := demoRoot(t)
		root := e.Root.Name()
		failed, err := failing.Nth(filepath.Dir(root), n, false, func() error {
			if err := Register(e, source); err != nil {
				return err
			}
			return Apply(context.Background(), e, true)
		})
		e.Close()
		if failed == failing.None {
			must(t, err)
			break
		}
		if err != nil {
			refused++
		} else {
			applied++
		}
		settle(t, root)
		left := held(t, root, "hello.txt") + "," + held(t, root, "welcome.txt")
		if left != "text,text" && (left != "," || err == nil) {
			t.Fatalf("call %d (system call %d, error %v) left %q", n, failed, err, left)
		}
	}
	if refused < 50 {
		t.Fatalf("only %d failures were reported, %d did no harm", refused, applied)
	}
}
